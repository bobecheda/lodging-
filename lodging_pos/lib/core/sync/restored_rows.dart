import 'package:drift/drift.dart';

import '../audit/audit_writer.dart';
import '../database/database.dart';
import '../database/desk_meta.dart';
import '../database/desk_startup.dart' show receiptSerial;
import 'sync_store.dart';

/// Catching up with the cloud (story/desk-db-guards-3, docs/sync.md
/// "Catching up"): after the cloud proved this file behind it, or after a
/// dead disk, the owner brings this desk's records back from the cloud
/// with the technician's one-time code.

/// What a catch-up brought back: rows added and rows brought up to date,
/// per table, and the receipt counter before and after.
final class CatchUpReport {
  const CatchUpReport({
    required this.added,
    required this.updated,
    required this.counterBefore,
    required this.counterAfter,
    this.withoutPassword = 0,
  });

  final Map<String, int> added;
  final Map<String, int> updated;
  final int counterBefore;
  final int counterAfter;

  /// People who came back with no password here: disabled, to be given a
  /// new one.
  final int withoutPassword;

  int get total =>
      [...added.values, ...updated.values].fold(0, (a, b) => a + b);

  Map<String, Object?> toJson() => {
    'added': added,
    'updated': updated,
    'counter_before': counterBefore,
    'counter_after': counterAfter,
    'without_password': withoutPassword,
  };
}

/// The desk isn't behind the cloud: there is nothing to catch up.
final class CatchUpNotNeeded implements Exception {
  const CatchUpNotNeeded();

  @override
  String toString() => 'This desk isn’t behind the cloud.';
}

/// Work done on this PC and not sent yet clashes with what the cloud
/// holds (a receipt number used twice, two open shifts, a bed let twice,
/// a record changed both here and there). Nothing was written; guards-4
/// sorts these out.
final class CatchUpClash implements Exception {
  const CatchUpClash(this.clashes);

  /// One plain line per clash.
  final List<String> clashes;

  @override
  String toString() => clashes.join('\n');
}

/// The password hash of a user who came back from the cloud with none
/// here (the cloud never keeps one): it matches no password, and the user
/// comes back disabled, to be given a new password.
const restoredPasswordHash = '!restored-from-cloud';

/// The third write path (test/policy/single_write_path_test.dart): rows a
/// catch-up brings back from the cloud, written as the cloud holds them,
/// with no audit or outbox rows of their own (their audit rows come with
/// them, and they are in the cloud already). The catch-up as a whole is
/// audited (`desk.restore_caught_up`).
class RestoredRows {
  RestoredRows(this._db);

  final AppDatabase _db;

  /// What comes back, parents before children: the desk's tables, then the
  /// owner's decisions (a paid refund needs its approval here first).
  static const tables = [...SyncStore.deskTables, ...SyncStore.ownerTables];

  /// Rows that never change once written (their own triggers refuse it).
  static const _insertOnly = {
    'audit_log',
    'drawer_events',
    'refund_decisions',
    'price_decisions',
    'cash_reviews',
  };

  /// A refund's payout columns (`refunds_paid_once`): a refund is written
  /// unpaid first, and paid once its approval is here.
  static const _payout = [
    'paid_at',
    'method',
    'mpesa_code',
    'shift_id',
    'paid_by',
    'receipt_number',
    'payout_phone',
  ];

  static const _withdrawal = [
    'withdrawn_at',
    'withdrawn_by',
    'withdraw_reason',
  ];

  static String _keyOf(String table) => table == 'settings' ? 'key' : 'id';

  TableInfo<Table, Object?> _info(String table) =>
      _db.allTables.firstWhere((t) => t.actualTableName == table);

  static Insertable<Object?> _row(String table, Map<String, Object?> json) {
    const s = auditJsonSerializer;
    return switch (table) {
      'users' => UserRow.fromJson(json, serializer: s),
      'settings' => SettingRow.fromJson(json, serializer: s),
      'bed_categories' => BedCategoryRow.fromJson(json, serializer: s),
      'rooms' => RoomRow.fromJson(json, serializer: s),
      'beds' => BedRow.fromJson(json, serializer: s),
      'housekeepers' => HousekeeperRow.fromJson(json, serializer: s),
      'guests' => GuestRow.fromJson(json, serializer: s),
      'shifts' => ShiftRow.fromJson(json, serializer: s),
      'drawer_events' => DrawerEventRow.fromJson(json, serializer: s),
      'stays' => StayRow.fromJson(json, serializer: s),
      'payments' => PaymentRow.fromJson(json, serializer: s),
      'stay_charges' => StayChargeRow.fromJson(json, serializer: s),
      'refunds' => RefundRow.fromJson(json, serializer: s),
      'price_requests' => PriceRequestRow.fromJson(json, serializer: s),
      'housekeeping_tasks' => HousekeepingTaskRow.fromJson(json, serializer: s),
      'inventory_items' => InventoryItemRow.fromJson(json, serializer: s),
      'inventory_movements' => InventoryMovementRow.fromJson(
        json,
        serializer: s,
      ),
      'voids' => VoidRow.fromJson(json, serializer: s),
      'expenses' => ExpenseRow.fromJson(json, serializer: s),
      'audit_log' => AuditLogRow.fromJson(json, serializer: s),
      'refund_decisions' => RefundDecisionRow.fromJson(json, serializer: s),
      'price_decisions' => PriceDecisionRow.fromJson(json, serializer: s),
      'cash_reviews' => CashReviewRow.fromJson(json, serializer: s),
      _ => throw ArgumentError.value(table, 'table', 'not brought back'),
    };
  }

  /// Every row of [table] here, by key, as JSON.
  Future<Map<String, Map<String, Object?>>> _here(String table) async {
    final key = _keyOf(table);
    final here = <String, Map<String, Object?>>{};
    for (final r in await _db.select(_info(table)).get()) {
      final json = (r! as DataClass).toJson(serializer: auditJsonSerializer);
      here[json[key]! as String] = json;
    }
    return here;
  }

  static DateTime? _updatedAt(Map<String, Object?> row) =>
      switch (row['updated_at']) {
        final String at => DateTime.parse(at).toUtc(),
        _ => null,
      };

  /// Writes [rows] (table → the cloud's rows) into this file, in one
  /// transaction: rows missing here are added, rows the cloud has newer are
  /// brought up to date, the rest are left alone, so running it twice
  /// changes nothing the second time. The receipt counter moves above the
  /// cloud's highest number from this desk. Throws [CatchUpClash], with
  /// nothing written, when work not sent from here clashes with the cloud.
  ///
  /// [fresh]: a fresh install taking back a dead disk's desk, whose only
  /// rows are the seed's: the cloud's version wins wherever it differs.
  /// [owner]: the owner, who comes back able to sign in with the password
  /// the cloud just checked (everyone else comes back disabled).
  Future<CatchUpReport> apply(
    Map<String, List<Map<String, Object?>>> rows, {
    bool fresh = false,
    ({String id, String passwordHash})? owner,
  }) => _db.transaction(() async {
    final deviceId = await _db.deviceId();
    final clashes = await _clashes(rows, deviceId);
    if (clashes.isNotEmpty) throw CatchUpClash(clashes);

    final added = <String, int>{};
    final updated = <String, int>{};
    void count(Map<String, int> m, String t) => m[t] = (m[t] ?? 0) + 1;
    final paidLater = <Map<String, Object?>>[];
    var withoutPassword = 0;
    final decisions = {
      for (final d in rows['price_decisions'] ?? const [])
        d['request_id']! as String: d,
    };

    for (final table in tables) {
      final cloud = rows[table] ?? const [];
      if (cloud.isEmpty) continue;
      final info = _info(table);
      final here = await _here(table);
      final key = _keyOf(table);
      final missing = <Map<String, Object?>>[];
      // Updates first: a stay closed there frees its bed for the next
      // stay added after it (one active stay per bed, one open shift).
      for (final row in cloud) {
        final mine = here[row[key]! as String];
        if (mine == null) {
          missing.add(row);
          continue;
        }
        if (_insertOnly.contains(table)) continue;
        final theirs = _updatedAt(row);
        final ours = _updatedAt(mine);
        if (theirs == null ||
            ours == null ||
            (fresh ? theirs == ours : !theirs.isAfter(ours))) {
          continue;
        }
        final full = table == 'users'
            ? {...row, 'password_hash': mine['password_hash']}
            : row;
        if (table == 'refunds' &&
            mine['paid_at'] == null &&
            row['paid_at'] != null) {
          paidLater.add(full);
        } else {
          await _db.update(info).replace(_row(table, full));
        }
        count(updated, table);
      }
      missing.sort(
        (a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'),
      );
      for (final row in missing) {
        switch (table) {
          case 'users' when owner != null && row['id'] == owner.id:
            await _db
                .into(info)
                .insert(
                  _row(table, {
                    ...row,
                    'password_hash': owner.passwordHash,
                    'must_change_password': false,
                  }),
                );
          case 'users':
            withoutPassword++;
            await _db
                .into(info)
                .insert(
                  _row(table, {
                    ...row,
                    'password_hash': restoredPasswordHash,
                    'is_active': false,
                    'must_change_password': true,
                  }),
                );
          case 'refunds' when row['paid_at'] != null:
            await _db
                .into(info)
                .insert(
                  _row(table, {
                    ...row,
                    for (final c in _payout) c: null,
                    'updated_at': row['created_at'],
                  }),
                );
            paidLater.add(row);
          case 'price_requests':
            await _priceRequest(info, row, decisions[row['id']]);
          default:
            await _db.into(info).insert(_row(table, row));
        }
        count(added, table);
      }
    }
    // Paid once their approvals are here.
    for (final row in paidLater) {
      await _db.update(_info('refunds')).replace(_row('refunds', row));
    }

    final top = [
      for (final t in ['payments', 'refunds'])
        for (final r in rows[t] ?? const <Map<String, Object?>>[])
          if (r['device_id'] == deviceId)
            receiptSerial(r['receipt_number'] as String?),
    ].fold(0, (a, b) => a > b ? a : b);
    final (before, after) = await raiseReceiptCounter(_db, top + 1);
    return CatchUpReport(
      added: added,
      updated: updated,
      counterBefore: before,
      counterAfter: after,
      withoutPassword: withoutPassword,
    );
  });

  /// A price request added as it was asked (open: one open per category),
  /// then decided or withdrawn as the cloud has it, so the next request of
  /// its category finds it closed.
  Future<void> _priceRequest(
    TableInfo<Table, Object?> info,
    Map<String, Object?> row,
    Map<String, Object?>? decision,
  ) async {
    final withdrawn = row['withdrawn_at'] != null;
    await _db
        .into(info)
        .insert(
          _row('price_requests', {
            ...row,
            if (withdrawn) ...{
              for (final c in _withdrawal) c: null,
              'updated_at': row['created_at'],
            },
          }),
        );
    if (withdrawn) {
      await _db.update(info).replace(_row('price_requests', row));
    }
    if (decision != null) {
      await _db
          .into(_info('price_decisions'))
          .insert(_row('price_decisions', decision));
    }
  }

  /// What not sent from here clashes with the cloud's [rows]; empty when
  /// nothing does.
  Future<List<String>> _clashes(
    Map<String, List<Map<String, Object?>>> rows,
    String deviceId,
  ) async {
    final unsent = <String, Map<String, Object?>>{};
    for (final o in await SyncStore(_db).unsent(limit: 1 << 30)) {
      unsent['${o.targetTable}/${o.targetRowId}'] = SyncStore.fromOutbox(o).row;
    }
    for (final seq in (await SyncStore(_db).held()).keys) {
      final o = SyncStore.fromOutbox(await SyncStore(_db).outboxRow(seq));
      unsent['${o.table}/${o.row[_keyOf(o.table)]}'] = o.row;
    }
    final clashes = <String>[];
    String short(Object? id) {
      final s = '$id';
      return s.length > 8 ? s.substring(0, 8) : s;
    }

    // A record changed both here (not sent) and in the cloud.
    for (final table in tables) {
      if (_insertOnly.contains(table)) continue;
      final cloud = rows[table] ?? const [];
      if (cloud.isEmpty) continue;
      final key = _keyOf(table);
      Map<String, Map<String, Object?>>? here;
      for (final row in cloud) {
        if (!unsent.containsKey('$table/${row[key]}')) continue;
        here ??= await _here(table);
        final mine = here[row[key]! as String];
        if (mine != null && _updatedAt(mine) != _updatedAt(row)) {
          clashes.add(
            '${table.replaceAll('_', ' ')} ${short(row[key])} was changed '
            'here and in the cloud.',
          );
        }
      }
    }

    // A receipt number given here (not sent) to another payment or payout
    // than in the cloud.
    final cloudReceipts = {
      for (final t in ['payments', 'refunds'])
        for (final r in rows[t] ?? const <Map<String, Object?>>[])
          if (r['receipt_number'] case final String n) n: r['id'],
    };
    for (final MapEntry(key: ref, value: row) in unsent.entries) {
      if (!ref.startsWith('payments/') && !ref.startsWith('refunds/')) {
        continue;
      }
      final number = row['receipt_number'];
      final theirs = cloudReceipts[number];
      if (number != null && theirs != null && theirs != row['id']) {
        clashes.add(
          'Receipt $number was given here and in the cloud to different '
          'payments.',
        );
      }
    }

    // Two open shifts: this file's (not in the cloud) and the cloud's.
    final cloudShifts = {
      for (final s in rows['shifts'] ?? const <Map<String, Object?>>[])
        s['id']! as String: s,
    };
    final cloudOpen = [
      for (final s in cloudShifts.values)
        if (s['status'] == 'open' && s['device_id'] == deviceId) s['id'],
    ].firstOrNull;
    final hereOpen =
        await (_db.select(_db.shifts)..where(
              (s) => s.status.equals('open') & s.deviceId.equals(deviceId),
            ))
            .getSingleOrNull();
    if (cloudOpen != null &&
        hereOpen != null &&
        hereOpen.id != cloudOpen &&
        !cloudShifts.containsKey(hereOpen.id)) {
      clashes.add(
        'Shift ${short(hereOpen.id)} is open here and shift '
        '${short(cloudOpen)} in the cloud.',
      );
    }

    // A bed let here (not sent) and in the cloud to different guests.
    final cloudStays = {
      for (final s in rows['stays'] ?? const <Map<String, Object?>>[])
        s['id']! as String: s,
    };
    final cloudActive = {
      for (final s in cloudStays.values)
        if (s['status'] == 'active') s['bed_id']: s['id'],
    };
    for (final s in await (_db.select(
      _db.stays,
    )..where((s) => s.status.equals('active'))).get()) {
      if (cloudStays.containsKey(s.id)) continue;
      final theirs = cloudActive[s.bedId];
      if (theirs != null) {
        clashes.add(
          'Bed ${s.roomNumber}${s.bedLabel} was let here and in the cloud '
          'to different guests.',
        );
      }
    }
    return clashes;
  }
}
