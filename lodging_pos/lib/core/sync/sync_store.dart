import 'dart:convert';

import 'package:drift/drift.dart';

import '../audit/audit_writer.dart';
import '../database/database.dart';
import 'cloud.dart';
import 'desk_behind.dart';

/// The desk's side of sync in the database: its bookkeeping (`sync_state`),
/// the outbox queue, and the first upload's snapshot reads. Local only;
/// nothing here goes through the writer or is audited.
class SyncStore {
  SyncStore(this._db);

  final AppDatabase _db;

  // ── Keys in sync_state ─────────────────────────────────────────────────

  /// The desk's cloud account email; present once connected.
  static const deskEmail = 'desk_email';

  /// The owner's cloud email (their sign-in on the phone).
  static const ownerEmail = 'owner_email';

  /// The first upload: the outbox's highest seq when it started (rows up
  /// to it are covered by the snapshot), how many rows it has and has
  /// sent, the last key sent per table ("*" once a table is done), and
  /// "yes" once the cloud has it all.
  static const uploadMaxSeq = 'upload.max_seq';
  static const uploadTotal = 'upload.total';
  static const uploadSent = 'upload.sent';
  static String uploadAfter(String table) => 'upload.after.$table';
  static const uploadDone = 'upload.done';

  static const lastPushAt = 'last_push_at';

  /// The refused row stopping the queue: "table id: message".
  static const problem = 'problem';

  /// A void (AD-7) or drawer count (Story B2) row the cloud refused, held
  /// aside so it never stops the queue: `held.<seq>` = "table id: message".
  /// Tried again at each start.
  static const heldTables = {'voids', 'drawer_events'};

  static const heldPrefix = 'held.';
  static String heldKey(int seq) => '$heldPrefix$seq';

  /// The pull's cursor: the last `server_seq` applied (sync-2).
  static const pullAfter = 'pull.after';

  /// The PC's clock minus the server's, in seconds, from the last pull.
  static const clockOffset = 'clock.offset_s';

  /// "on" while the clock warning lasts (an episode), across restarts.
  static const clockWarning = 'clock.warning';

  /// The owner's password (owner-app-3): the latest change the cloud
  /// recorded (from the pull, ISO time) and the change this desk's own copy
  /// is up to date with. While the first is later, the desk's copy is
  /// refused at sign-in.
  static const passwordCloudAt = 'password.cloud_at';
  static const passwordDeskAt = 'password.desk_at';

  /// What proved this file behind the cloud ([BehindEvidence] as JSON,
  /// story/desk-db-guards-2). Once set, sync stops and the desk refuses at
  /// every start, sign-in and lock until the data folder is replaced.
  static const behindKey = 'behind';

  // ── What goes up, in which order ───────────────────────────────────────

  /// The desk's tables, parents before children, so every foreign key
  /// finds its row already in the cloud.
  static const deskTables = [
    'users',
    'settings',
    'bed_categories',
    'rooms',
    'beds',
    'housekeepers',
    'guests',
    'shifts',
    'drawer_events',
    'stays',
    'payments',
    'stay_charges',
    'refunds',
    'price_requests',
    'housekeeping_tasks',
    'inventory_items',
    'inventory_movements',
    'voids',
    'expenses',
    'audit_log',
  ];

  /// The owner's tables: written in the cloud first, only through the
  /// owner's sign-in (the first upload sends the earlier ones).
  static const ownerTables = [
    'refund_decisions',
    'price_decisions',
    'cash_reviews',
  ];

  // ── Bookkeeping ────────────────────────────────────────────────────────

  Future<String?> get(String key) async => (await (_db.select(
    _db.syncState,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<int> getInt(String key) async =>
      int.tryParse(await get(key) ?? '') ?? 0;

  /// Stores [value] under [key]; null removes it.
  Future<void> set(String key, Object? value) async {
    if (value == null) {
      await (_db.delete(_db.syncState)..where((s) => s.key.equals(key))).go();
    } else {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(key: key, value: '$value'),
          );
    }
  }

  /// The evidence this file is behind the cloud, or null.
  Future<BehindEvidence?> behind() async {
    final json = await get(behindKey);
    if (json == null) return null;
    try {
      return BehindEvidence.fromJson(
        (jsonDecode(json) as Map).cast<String, Object?>(),
      );
    } on Object {
      // Unreadable is still behind: never let a damaged key reopen sync.
      return BehindEvidence(
        reasons: const [BehindReason.missingSubject],
        foundAt: DateTime.utc(1970),
        detail: 'a record this desk can no longer read',
      );
    }
  }

  Future<void> setBehind(BehindEvidence evidence) =>
      set(behindKey, jsonEncode(evidence.toJson()));

  /// What the file holds, to compare with the cloud's [state]: how many of
  /// the cloud's recent audit ids it lacks, its newest own audit row
  /// ([deviceId]'s; pulled rows from the phone don't count), the receipt
  /// counter and whether the cloud's open shift is here.
  Future<DeskHere> deskHere(String deviceId, DeskCloudState state) async {
    Future<Object?> scalar(String sql, List<Variable> vars) async =>
        (await _db.customSelect(sql, variables: vars).getSingleOrNull())
            ?.data
            .values
            .first;
    final lastAudit = await scalar(
      'SELECT MAX(created_at) AS v FROM audit_log WHERE device_id = ?',
      [Variable(deviceId)],
    );
    final next = await scalar(
      'SELECT next_number AS v FROM receipt_counter WHERE device_id = ?',
      [Variable(deviceId)],
    );
    final open = state.openShiftId;
    final known =
        open != null &&
        await scalar('SELECT COUNT(*) AS v FROM shifts WHERE id = ?', [
              Variable(open),
            ]) !=
            0;
    final lastReceipt = await scalar(
      'SELECT receipt_number AS v FROM payments WHERE device_id = ? '
      'ORDER BY created_at DESC LIMIT 1',
      [Variable(deviceId)],
    );
    final ids = state.recentAuditIds;
    final present = ids.isEmpty
        ? 0
        : await scalar(
            'SELECT COUNT(*) AS v FROM audit_log WHERE id IN '
            '(${List.filled(ids.length, '?').join(', ')})',
            [for (final id in ids) Variable(id)],
          ) as int;
    return DeskHere(
      missingAuditRows: ids.length - present,
      lastOwnAuditAt: switch (lastAudit) {
        final String at => DateTime.parse(at).toUtc(),
        _ => null,
      },
      nextReceiptNumber: next is int ? next : 1,
      openShiftKnown: known,
      lastReceipt: lastReceipt as String?,
    );
  }

  /// Removes every key starting with [prefix].
  Future<void> clear(String prefix) =>
      (_db.delete(_db.syncState)..where((s) => s.key.like('$prefix%'))).go();

  // ── The outbox ─────────────────────────────────────────────────────────

  /// Unsent rows waiting their turn (held voids aside).
  Selectable<int> _pending() => _db
      .customSelect(
        'SELECT count(*) AS n FROM outbox WHERE sent_at IS NULL AND seq NOT IN '
        "(SELECT CAST(substr(key, ${heldPrefix.length + 1}) AS INTEGER) "
        "FROM sync_state WHERE key LIKE '$heldPrefix%')",
        readsFrom: {_db.outbox, _db.syncState},
      )
      .map((r) => r.read<int>('n'));

  Future<int> pendingCount() => _pending().getSingle();

  Stream<int> watchPending() => _pending().watchSingle();

  /// The oldest [limit] unsent rows, in the order they were written, held
  /// voids aside.
  Future<List<OutboxRow>> unsent({required int limit}) async {
    final held = (await this.held()).keys;
    return (_db.select(_db.outbox)
          ..where((o) => o.sentAt.isNull() & o.seq.isNotIn(held))
          ..orderBy([(o) => OrderingTerm.asc(o.seq)])
          ..limit(limit))
        .get();
  }

  /// The void rows held aside: seq → "voids id: message".
  Future<Map<int, String>> held() async => {
    for (final s in await (_db.select(
      _db.syncState,
    )..where((s) => s.key.like('$heldPrefix%'))).get())
      int.parse(s.key.substring(heldPrefix.length)): s.value,
  };

  /// Holds outbox row [seq] aside with the cloud's [message].
  Future<void> hold(int seq, String message) async {
    await recordFailure(seq, message);
    await set(heldKey(seq), message);
  }

  /// Puts [seq] back in the queue (sent, or to be tried again).
  Future<void> release(int seq) => set(heldKey(seq), null);

  Future<OutboxRow> outboxRow(int seq) =>
      (_db.select(_db.outbox)..where((o) => o.seq.equals(seq))).getSingle();

  /// The highest seq written so far (0 for an empty outbox).
  Future<int> maxSeq() async {
    final max = _db.outbox.seq.max();
    return (await (_db.selectOnly(
          _db.outbox,
        )..addColumns([max])).getSingle()).read(max) ??
        0;
  }

  Future<void> markSent(Iterable<int> seqs, DateTime at) =>
      (_db.update(_db.outbox)..where((o) => o.seq.isIn(seqs))).write(
        OutboxCompanion(sentAt: Value(at), lastError: const Value(null)),
      );

  /// The snapshot covered these: rows up to [seq] still unsent.
  Future<void> markSentUpTo(int seq, DateTime at) =>
      (_db.update(
            _db.outbox,
          )..where((o) => o.seq.isSmallerOrEqualValue(seq) & o.sentAt.isNull()))
          .write(OutboxCompanion(sentAt: Value(at)));

  Future<void> recordFailure(int seq, String error) => _db.customUpdate(
    'UPDATE outbox SET attempts = attempts + 1, last_error = ? WHERE seq = ?',
    variables: [Variable.withString(error), Variable.withInt(seq)],
    updates: {_db.outbox},
  );

  /// Sent rows older than [before] are dropped; unsent ones are kept.
  Future<int> pruneSent(DateTime before) => (_db.delete(
    _db.outbox,
  )..where((o) => o.sentAt.isSmallerThanValue(before))).go();

  /// Queues [payloadJson] for [table]'s row [rowId], written at [at]; its
  /// seq. For a catch-up's fixes (story/desk-db-guards-4), outside
  /// `writeWithAudit`.
  Future<int> enqueue(
    String table,
    String rowId,
    String payloadJson,
    DateTime at,
  ) => _db
      .into(_db.outbox)
      .insert(
        OutboxCompanion.insert(
          targetTable: table,
          targetRowId: rowId,
          payloadJson: payloadJson,
          createdAt: at,
        ),
      );

  /// Unsent rows [seqs] now carry [payloadJson] (a catch-up changed the row
  /// they queued).
  Future<void> rewrite(Iterable<int> seqs, String payloadJson) =>
      (_db.update(_db.outbox)
            ..where((o) => o.seq.isIn(seqs) & o.sentAt.isNull()))
          .write(OutboxCompanion(payloadJson: Value(payloadJson)));

  /// Unsent rows [first] go before every other unsent row: the others move
  /// to the end of the queue, in their order, keeping their failures and
  /// their place aside if held.
  Future<void> putFirst(Set<int> first) async {
    if (first.isEmpty) return;
    final last = first.reduce((a, b) => a > b ? a : b);
    final held = await this.held();
    final rest =
        await (_db.select(_db.outbox)
              ..where(
                (o) =>
                    o.sentAt.isNull() &
                    o.seq.isNotIn(first) &
                    o.seq.isSmallerThanValue(last),
              )
              ..orderBy([(o) => OrderingTerm.asc(o.seq)]))
            .get();
    for (final o in rest) {
      final seq = await maxSeq() + 1;
      await _db.customUpdate(
        'UPDATE outbox SET seq = ? WHERE seq = ?',
        variables: [Variable.withInt(seq), Variable.withInt(o.seq)],
        updates: {_db.outbox},
      );
      if (held[o.seq] case final message?) {
        await set(heldKey(o.seq), null);
        await set(heldKey(seq), message);
      }
    }
  }

  /// The outbox row as the cloud takes it.
  static CloudRow fromOutbox(OutboxRow o) => cloudRow(
    o.targetTable,
    (jsonDecode(o.payloadJson) as Map).cast<String, Object?>(),
  );

  /// A row as it goes up: no password hash ever leaves the desk, and rows
  /// queued before v6 say `supervisor`, not `admin`.
  static CloudRow cloudRow(String table, Map<String, Object?> row) {
    if (table != 'users') return CloudRow(table, row);
    return CloudRow(table, {
      for (final MapEntry(:key, :value) in row.entries)
        if (key != 'password_hash')
          key: key == 'role' && value == 'admin' ? 'supervisor' : value,
    });
  }

  // ── The snapshot ───────────────────────────────────────────────────────

  TableInfo<Table, Object?> _table(String name) =>
      _db.allTables.firstWhere((t) => t.actualTableName == name);

  static String _key(String table) => table == 'settings' ? 'key' : 'id';

  /// Row counts of every table the first upload sends, read together with
  /// the outbox's highest seq in one transaction.
  Future<({int maxSeq, int total})> snapshotStart() =>
      _db.transaction(() async {
        final seq = await maxSeq();
        var total = 0;
        for (final table in [...deskTables, ...ownerTables]) {
          total += await count(table);
        }
        return (maxSeq: seq, total: total);
      });

  Future<int> count(String table) async {
    final row = await _db
        .customSelect('SELECT count(*) AS n FROM "$table"')
        .getSingle();
    return row.read<int>('n');
  }

  /// Up to [limit] rows of [table] after key [after], in key order, as the
  /// cloud takes them.
  Future<List<CloudRow>> rowsAfter(
    String table,
    String? after, {
    required int limit,
  }) async {
    final info = _table(table);
    final key = _key(table);
    final rows = await _db
        .customSelect(
          'SELECT * FROM "$table" WHERE "$key" > ? ORDER BY "$key" LIMIT ?',
          variables: [
            Variable.withString(after ?? ''),
            Variable.withInt(limit),
          ],
          readsFrom: {info},
        )
        .get();
    return [
      for (final r in rows)
        cloudRow(
          table,
          (await info.map(r.data) as DataClass).toJson(
            serializer: auditJsonSerializer,
          ),
        ),
    ];
  }

  /// The key a [rowsAfter] page ended at.
  static String lastKey(List<CloudRow> page) =>
      page.last.row[_key(page.last.table)]! as String;

  /// Current prices: {category id: price}.
  Future<Map<String, int>> prices() async => {
    for (final c in await _db.select(_db.bedCategories).get())
      c.id: c.pricePerNight,
  };
}
