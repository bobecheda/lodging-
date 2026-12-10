import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../audit/audit_writer.dart';
import '../clock/nairobi.dart';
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
    this.fixes = const [],
  });

  final Map<String, int> added;
  final Map<String, int> updated;
  final int counterBefore;
  final int counterAfter;

  /// People who came back with no password here: disabled, to be given a
  /// new one.
  final int withoutPassword;

  /// What a clash with work not sent from here was sorted out to, one plain
  /// line each, for the owner (story/desk-db-guards-4). Each is audited
  /// too (`restore.*`). No guest's name: they go into the audit trail.
  final List<String> fixes;

  int get total =>
      [...added.values, ...updated.values].fold(0, (a, b) => a + b);

  Map<String, Object?> toJson() => {
    'added': added,
    'updated': updated,
    'counter_before': counterBefore,
    'counter_after': counterAfter,
    'without_password': withoutPassword,
    'fixes': fixes,
  };
}

/// The desk isn't behind the cloud: there is nothing to catch up.
final class CatchUpNotNeeded implements Exception {
  const CatchUpNotNeeded();

  @override
  String toString() => 'This desk isn’t behind the cloud.';
}

/// Work done on this PC and not sent yet clashes with what the cloud
/// holds in a way only the technician can sort out (story/desk-db-guards-4:
/// a shift closed in both places on different counts, a refund paid in both
/// places, one M-Pesa code on two payments). Nothing was written. Everything
/// else a catch-up sorts out itself ([CatchUpReport.fixes]).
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
///
/// Since guards-4 it also sorts out what clashes with work not sent from
/// here. Those fixes are new changes: each gets its outbox row (the ones
/// the cloud needs before this desk's unsent work go first in the queue)
/// and a `restore.*` audit entry, by the owner catching up.
class RestoredRows {
  RestoredRows(this._db, this._audit);

  final AppDatabase _db;
  final AuditWriter _audit;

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
      _time(row['updated_at']);

  static DateTime? _time(Object? v) => switch (v) {
    final String at => DateTime.parse(at).toUtc(),
    _ => null,
  };

  /// Writes [rows] (table → the cloud's rows) into this file, in one
  /// transaction: rows missing here are added, rows the cloud has newer are
  /// brought up to date, the rest are left alone, so running it twice
  /// changes nothing the second time. The receipt counter moves above the
  /// highest number from this desk, here or in the cloud.
  ///
  /// Work not sent from here that clashes with the cloud is sorted out
  /// (guards-4, [CatchUpReport.fixes]), by [by], the owner catching up;
  /// what only the technician can sort out throws [CatchUpClash], with
  /// nothing written.
  ///
  /// [fresh]: a fresh install taking back a dead disk's desk, whose only
  /// rows are the seed's: the cloud's version wins wherever it differs.
  /// [owner]: the owner, who comes back able to sign in with the password
  /// the cloud just checked (everyone else comes back disabled).
  Future<CatchUpReport> apply(
    Map<String, List<Map<String, Object?>>> rows, {
    required String by,
    bool fresh = false,
    ({String id, String passwordHash})? owner,
  }) => _db.transaction(() async {
    final deviceId = await _db.deviceId();
    final store = SyncStore(_db);
    final unsent = await _unsent(store);
    final plan = await _plan(rows, deviceId, unsent);
    if (plan.refusals.isNotEmpty) throw CatchUpClash(plan.refusals);

    final fixes = _Fixes(_db, store, unsent, now: _audit.now(), by: by);
    final added = <String, int>{};
    final updated = <String, int>{};
    void count(Map<String, int> m, String t) => m[t] = (m[t] ?? 0) + 1;
    final paidLater = <Map<String, Object?>>[];
    var withoutPassword = 0;
    final decisions = {
      for (final d in rows['price_decisions'] ?? const [])
        d['request_id']! as String: d,
    };

    // Receipt numbers: everything from this desk, here or in the cloud;
    // this PC's that the cloud gave to another payment take the next ones.
    var top = 0;
    for (final t in ['payments', 'refunds']) {
      for (final r in [
        ...rows[t] ?? const <Map<String, Object?>>[],
        ...(await _here(t)).values,
      ]) {
        if (r['device_id'] != deviceId) continue;
        final n = receiptSerial(r['receipt_number'] as String?);
        if (n > top) top = n;
      }
    }
    final numbers = <String, String>{};
    for (final (table, mine) in plan.renumber) {
      final old = mine['receipt_number']! as String;
      numbers['$table/${mine['id']}'] =
          '${old.replaceFirst(RegExp(r'\d+$'), '')}'
          '${(++top).toString().padLeft(6, '0')}';
    }

    for (final table in tables) {
      // This PC's own rows that must change before the cloud's come in
      // (unique receipt numbers, one open shift, one active stay a bed).
      for (final (t, mine) in plan.renumber) {
        if (t != table) continue;
        final old = mine['receipt_number']! as String;
        final number = numbers['$t/${mine['id']}']!;
        await fixes.write(t, {
          ...mine,
          'receipt_number': number,
          'first_receipt_number': old,
        });
        fixes.note(
          'restore.receipt_renumbered',
          t,
          mine['id']! as String,
          {'receipt_number': number, 'first_receipt_number': old},
          'Receipt $old was given here and in the cloud to different '
              '${t == 'refunds' ? 'refunds' : 'payments'}: this PC’s is now '
              '$number (printed as $old).',
        );
      }
      if (table == 'shifts' && plan.shiftHere != null) {
        await fixes.write('shifts', {
          ...plan.shiftHere!,
          'after_restore': true,
        });
      }
      if (table == 'stays') {
        for (final (loser, winner) in plan.staysHere) {
          await fixes.write('stays', _closedFor(loser, winner, by));
        }
      }
      final cloud = rows[table] ?? const [];
      if (cloud.isEmpty) continue;
      final info = _info(table);
      final here = await _here(table);
      final key = _keyOf(table);
      final missing = <Map<String, Object?>>[];
      // Updates first: a stay closed there frees its bed for the next
      // stay added after it (one active stay per bed, one open shift).
      for (final row in cloud) {
        final ref = '$table/${row[key]}';
        final mine = here[row[key]! as String];
        if (mine == null) {
          missing.add(row);
          continue;
        }
        if (_insertOnly.contains(table)) continue;
        final theirs = _updatedAt(row);
        final ours = _updatedAt(mine);
        if (plan.keepHere.contains(ref)) {
          // This PC's change stands: it goes up stamped after the cloud's.
          if (ours != null && theirs != null && !ours.isAfter(theirs)) {
            if (table == 'shifts' && mine['status'] == 'closed') {
              await fixes.restamp(ref, after: theirs);
            } else {
              await fixes.write(table, mine, after: theirs);
            }
          }
          continue;
        }
        final take =
            plan.takeCloud.contains(ref) ||
            !(theirs == null ||
                ours == null ||
                (fresh ? theirs == ours : !theirs.isAfter(ours)));
        if (!take) continue;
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
        // What this PC had queued for it would only be refused or ignored.
        await fixes.settle(ref, table, full);
        count(updated, table);
      }
      missing.sort(
        (a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'),
      );
      for (final row in missing) {
        final ref = '$table/${row[key]}';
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
          case 'shifts' when ref == plan.shiftCloudRef:
            await fixes.write('shifts', {...row, 'after_restore': true});
          case 'stays' when plan.staysCloud.containsKey(row['id']):
            await fixes.write(
              'stays',
              _closedFor(row, plan.staysCloud[row['id']]!, by),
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

    // The other fixes, for the owner.
    if (plan.shiftNote case final n?) {
      fixes.note('restore.shift_after_restore', 'shifts', n.id, {
        'after_restore': true,
      }, n.line);
    }
    for (final b in plan.beds) {
      final bed = (await _here('beds'))[b.bedId]!;
      await fixes.write('beds', {...bed, 'restore_warning': b.warning});
      fixes.note('restore.bed_let_twice', 'beds', b.bedId, {
        'kept': b.keptStay,
        'closed': b.closedStay,
      }, b.warning);
    }
    for (final c in plan.changedBoth) {
      fixes.note('restore.changed_both', c.table, c.id, {
        'kept': c.keptHere ? 'here' : 'cloud',
      }, c.line);
    }

    final (before, after) = await raiseReceiptCounter(_db, top + 1);
    await fixes.finish(deviceId);
    return CatchUpReport(
      added: added,
      updated: updated,
      counterBefore: before,
      counterAfter: after,
      withoutPassword: withoutPassword,
      fixes: fixes.lines,
    );
  });

  /// [loser] closed when [winner] began, by [by]: a bed let twice.
  static Map<String, Object?> _closedFor(
    Map<String, Object?> loser,
    Map<String, Object?> winner,
    String by,
  ) => {
    ...loser,
    'status': 'closed',
    'checked_out_at': winner['check_in_at'],
    'checked_out_by': by,
  };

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

  /// This PC's unsent outbox rows (held ones too), by `table/key`: their
  /// seqs, oldest first, and the row as it was before the first of them
  /// (its `updated_at`; null for a row added here).
  Future<Map<String, _Unsent>> _unsent(SyncStore store) async {
    final out = <String, _Unsent>{};
    final rows = [
      ...await store.unsent(limit: 1 << 30),
      for (final seq in (await store.held()).keys) await store.outboxRow(seq),
    ]..sort((a, b) => a.seq.compareTo(b.seq));
    final before = <String, DateTime?>{};
    for (final o in rows) {
      final ref = '${o.targetTable}/${o.targetRowId}';
      final u = out[ref] ??= _Unsent();
      u.seqs.add(o.seq);
      if (o.targetTable != 'audit_log') continue;
      final audit = (jsonDecode(o.payloadJson) as Map).cast<String, Object?>();
      final entity = '${audit['entity']}/${audit['entity_id']}';
      if (before.containsKey(entity)) continue;
      final json = audit['before_json'];
      before[entity] = json is String
          ? _time((jsonDecode(json) as Map)['updated_at'])
          : null;
    }
    for (final MapEntry(:key, :value) in out.entries) {
      value.baseKnown = before.containsKey(key) && before[key] != null;
      value.base = before[key];
    }
    return out;
  }

  /// What the cloud's [rows] clash with here, and how each is sorted out.
  Future<_Plan> _plan(
    Map<String, List<Map<String, Object?>>> rows,
    String deviceId,
    Map<String, _Unsent> unsent,
  ) async {
    final plan = _Plan();
    String short(Object? id) {
      final s = '$id';
      return s.length > 8 ? s.substring(0, 8) : s;
    }

    List<Map<String, Object?>> cloudOf(String t) =>
        rows[t] ?? const <Map<String, Object?>>[];
    final roomNumbers = <String, String>{
      for (final r in [...(await _here('rooms')).values, ...cloudOf('rooms')])
        r['id']! as String: r['room_number']! as String,
    };
    final beds = <String, Map<String, Object?>>{
      ...await _here('beds'),
      for (final b in cloudOf('beds')) b['id']! as String: b,
    };
    String bedName(String bedId) {
      final b = beds[bedId];
      if (b == null) return 'A bed';
      return '${roomNumbers[b['room_id']] ?? ''}'
          '${b['label'] == 'A' ? '' : ' ${b['label']}'}';
    }

    final userNames = <String, String>{
      for (final u in [...(await _here('users')).values, ...cloudOf('users')])
        u['id']! as String: u['full_name']! as String,
    };

    // A record changed both here (not sent) and in the cloud since this
    // PC's copy: what is final wins (a closed shift or stay, a paid refund),
    // else the later change.
    for (final table in tables) {
      if (_insertOnly.contains(table) || table == 'payments') continue;
      final key = _keyOf(table);
      Map<String, Map<String, Object?>>? here;
      for (final row in cloudOf(table)) {
        final ref = '$table/${row[key]}';
        final pending = unsent[ref];
        if (pending == null) continue;
        final theirs = _updatedAt(row);
        here ??= await _here(table);
        final mine = here[row[key]! as String];
        if (mine == null || theirs == null) continue;
        final ours = _updatedAt(mine)!;
        if (ours == theirs) continue;
        // Final in both places, differently: whatever this PC had before.
        final finalBoth = switch (table) {
          'shifts' => mine['status'] == 'closed' && row['status'] == 'closed',
          'refunds' => mine['paid_at'] != null && row['paid_at'] != null,
          _ => false,
        };
        if (!finalBoth && (!pending.baseKnown || theirs == pending.base)) {
          continue;
        }
        final bool keepHere;
        switch (table) {
          case 'shifts'
              when mine['status'] == 'closed' && row['status'] == 'closed':
            plan.refusals.add(
              'Shift ${short(row['id'])} was closed here and in the cloud '
              'on different counts.',
            );
            continue;
          case 'shifts' when mine['status'] != row['status']:
            keepHere = mine['status'] == 'closed';
          case 'refunds' when mine['paid_at'] != null && row['paid_at'] != null:
            plan.refusals.add(
              'Refund ${short(row['id'])} was paid out here and in the '
              'cloud.',
            );
            continue;
          case 'refunds'
              when (mine['paid_at'] == null) != (row['paid_at'] == null):
            keepHere = mine['paid_at'] != null;
          case 'stays' when mine['status'] != row['status']:
            keepHere = mine['status'] == 'closed';
          default:
            keepHere = ours.isAfter(theirs);
        }
        (keepHere ? plan.keepHere : plan.takeCloud).add(ref);
        final what = switch (table) {
          'rooms' => 'Room ${row['room_number']}',
          'beds' => 'Bed ${bedName(row['id']! as String)}',
          'stays' =>
            'The stay in ${row['room_number']}'
                '${row['bed_label'] == 'A' ? '' : ' ${row['bed_label']}'}',
          'shifts' => '${userNames[row['user_id']] ?? 'A'}’s shift',
          'users' => 'Staff member ${row['full_name']}',
          'settings' => 'Setting ${row['key']}',
          'bed_categories' => 'Category ${row['name']}',
          _ => 'Record ${short(row[key])} (${table.replaceAll('_', ' ')})',
        };
        plan.changedBoth.add((
          table: table,
          id: row[key]! as String,
          keptHere: keepHere,
          line: keepHere
              ? '$what was changed here and in the cloud: this PC’s change '
                    'was kept.'
              : '$what was changed here and in the cloud: the cloud’s '
                    'change was taken.',
        ));
      }
    }

    // One M-Pesa code on two payments: only the technician can tell which.
    // A receipt number given here (not sent) to another payment or payout
    // than in the cloud: this PC's gets the next free number.
    final cloudCodes = <String, String>{};
    final cloudReceipts = <String, String>{};
    for (final t in ['payments', 'refunds']) {
      for (final r in cloudOf(t)) {
        if (r['mpesa_code'] case final String code) {
          cloudCodes[code.toUpperCase()] = r['id']! as String;
        }
        if (r['receipt_number'] case final String n) {
          cloudReceipts[n] = r['id']! as String;
        }
      }
    }
    for (final t in ['payments', 'refunds']) {
      for (final MapEntry(key: id, value: mine) in (await _here(t)).entries) {
        if (!unsent.containsKey('$t/$id')) continue;
        if (mine['mpesa_code'] case final String code) {
          final theirs = cloudCodes[code.toUpperCase()];
          if (theirs != null && theirs != id) {
            plan.refusals.add(
              'M-Pesa code $code was used here and in the cloud on '
              'different payments.',
            );
          }
        }
        final theirs = cloudReceipts[mine['receipt_number']];
        if (theirs != null && theirs != id) plan.renumber.add((t, mine));
      }
    }
    plan.renumber.sort(
      (a, b) =>
          '${a.$2['receipt_number']}'.compareTo('${b.$2['receipt_number']}'),
    );

    // Two open shifts, this PC's (not in the cloud) and the cloud's (not
    // here): the older stays open after the restore, taking no money.
    final hereShifts = await _here('shifts');
    final cloudShifts = {
      for (final s in cloudOf('shifts')) s['id']! as String: s,
    };
    bool taking(Map<String, Object?> s) =>
        s['status'] == 'open' &&
        s['after_restore'] != true &&
        s['device_id'] == deviceId;
    final cloudOpen = [
      for (final s in cloudShifts.values)
        if (taking(s) && !hereShifts.containsKey(s['id'])) s,
    ].firstOrNull;
    final hereOpen = [
      for (final s in hereShifts.values)
        if (taking(s) && !cloudShifts.containsKey(s['id'])) s,
    ].firstOrNull;
    if (cloudOpen != null && hereOpen != null) {
      final cloudOlder = !_time(cloudOpen['opened_at'])!
          .isAfter(_time(hereOpen['opened_at'])!);
      final older = cloudOlder ? cloudOpen : hereOpen;
      if (cloudOlder) {
        plan.shiftCloudRef = 'shifts/${cloudOpen['id']}';
      } else {
        plan.shiftHere = hereOpen;
      }
      final opened = _time(older['opened_at'])!;
      final name = userNames[older['user_id']];
      plan.shiftNote = (
        id: older['id']! as String,
        line:
            'Two shifts were open, here and in the cloud. '
            '${name == null ? 'The' : '$name’s'} shift opened '
            '${formatDayDate(opened)} ${formatTime(opened)} stays open after '
            'the restore and takes no money: a supervisor closes it on Cash, '
            'with a count.',
      );
    }

    // A bed let here (not sent) and in the cloud (not here) to different
    // guests: the later check-in keeps it; the other stay closes when the
    // later one began.
    final hereStays = await _here('stays');
    final cloudStays = {
      for (final s in cloudOf('stays')) s['id']! as String: s,
    };
    final cloudActive = {
      for (final s in cloudStays.values)
        if (s['status'] == 'active' && !hereStays.containsKey(s['id']))
          s['bed_id']! as String: s,
    };
    for (final mine in hereStays.values) {
      if (mine['status'] != 'active' || cloudStays.containsKey(mine['id'])) {
        continue;
      }
      final bedId = mine['bed_id']! as String;
      final theirs = cloudActive[bedId];
      if (theirs == null) continue;
      final hereLater = _time(mine['check_in_at'])!
          .isAfter(_time(theirs['check_in_at'])!);
      final (winner, loser) = hereLater ? (mine, theirs) : (theirs, mine);
      if (hereLater) {
        plan.staysCloud[theirs['id']! as String] = mine;
      } else {
        plan.staysHere.add((mine, theirs));
      }
      final kept = _time(winner['check_in_at'])!;
      final closed = _time(loser['check_in_at'])!;
      plan.beds.add((
        bedId: bedId,
        keptStay: winner['id']! as String,
        closedStay: loser['id']! as String,
        warning:
            'Bed ${bedName(bedId)} was let here and in the cloud. The guest '
            'checked in ${formatDayDate(kept)} ${formatTime(kept)} '
            '(${hereLater ? 'here' : 'in the cloud'}) keeps it; the stay from '
            '${formatDayDate(closed)} ${formatTime(closed)} was closed. Check '
            'who is in the bed.',
      ));
    }
    return plan;
  }
}

/// A row's unsent outbox rows here, and its `updated_at` before them.
final class _Unsent {
  final seqs = <int>[];
  bool baseKnown = false;
  DateTime? base;
}

/// What a catch-up does about the clashes it found.
final class _Plan {
  final refusals = <String>[];

  /// `table/key`: this PC's unsent change stands (it goes up stamped after
  /// the cloud's), or the cloud's replaces it.
  final keepHere = <String>{};
  final takeCloud = <String>{};
  final changedBoth =
      <({String table, String id, bool keptHere, String line})>[];

  final renumber = <(String, Map<String, Object?>)>[];

  /// The older of two open shifts: the cloud's (added open after the
  /// restore) or this PC's.
  String? shiftCloudRef;
  Map<String, Object?>? shiftHere;
  ({String id, String line})? shiftNote;

  /// A bed let twice: the cloud's stays that close (id → the stay that
  /// keeps the bed), or this PC's (with the cloud's that keeps it).
  final staysCloud = <String, Map<String, Object?>>{};
  final staysHere = <(Map<String, Object?>, Map<String, Object?>)>[];
  final beds =
      <({String bedId, String keptStay, String closedStay, String warning})>[];
}

/// The fixes' writes: rows changed here (stamped now), their outbox rows
/// and their audit entries.
final class _Fixes {
  _Fixes(
    this._db,
    this._store,
    this._unsent, {
    required this.now,
    required this.by,
  });

  final AppDatabase _db;
  final SyncStore _store;
  final Map<String, _Unsent> _unsent;
  final DateTime now;
  final String by;
  final _operation = const Uuid().v4();

  /// Outbox rows the cloud needs before this desk's unsent work.
  final _first = <int>{};
  final lines = <String>[];
  final _notes = <(String, String, String, Map<String, Object?>, String)>[];

  TableInfo<Table, Object?> _info(String table) =>
      _db.allTables.firstWhere((t) => t.actualTableName == table);

  /// Now, or just after [after] and [row]'s own stamp if either is later
  /// (a clock behind): the change must be the latest, here and there.
  String _stamp(Map<String, Object?> row, {DateTime? after}) {
    var at = now;
    for (final t in [RestoredRows._updatedAt(row), after]) {
      if (t != null && !at.isAfter(t)) {
        at = t.add(const Duration(milliseconds: 1));
      }
    }
    return at.toIso8601String();
  }

  /// Writes [row] of [table] here, stamped now, and queues it: over this
  /// PC's unsent rows for it, or first in the queue (the cloud needs it
  /// before this desk's unsent work).
  Future<void> write(
    String table,
    Map<String, Object?> row, {
    DateTime? after,
  }) async {
    final key = RestoredRows._keyOf(table);
    final id = row[key]! as String;
    final info = _info(table);
    final exists = await _db
        .customSelect(
          'SELECT 1 FROM "$table" WHERE "$key" = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    final stamped = {...row, 'updated_at': _stamp(row, after: after)};
    if (exists != null) {
      await _db.update(info).replace(RestoredRows._row(table, stamped));
    } else {
      await _db.into(info).insert(RestoredRows._row(table, stamped));
    }
    final payload = jsonEncode(SyncStore.cloudRow(table, stamped).row);
    final pending = _unsent['$table/$id'];
    if (pending != null) {
      await _store.rewrite(pending.seqs, payload);
    } else {
      _first.add(await _store.enqueue(table, id, payload, now));
    }
  }

  /// This PC's unsent rows for [ref] go up stamped after [after], so the
  /// cloud takes them over its own (the row here can't change: a closed
  /// shift).
  Future<void> restamp(String ref, {required DateTime after}) async {
    final pending = _unsent[ref];
    if (pending == null) return;
    for (final seq in pending.seqs) {
      final o = await _store.outboxRow(seq);
      final row = (jsonDecode(o.payloadJson) as Map).cast<String, Object?>();
      await _store.rewrite([
        seq,
      ], jsonEncode({...row, 'updated_at': _stamp(row, after: after)}));
    }
  }

  /// The cloud's [row] replaced this PC's at [ref]: this PC's unsent rows
  /// for it carry the cloud's own, so they change nothing there.
  Future<void> settle(
    String ref,
    String table,
    Map<String, Object?> row,
  ) async {
    final pending = _unsent[ref];
    if (pending == null) return;
    await _store.rewrite(
      pending.seqs,
      jsonEncode(SyncStore.cloudRow(table, row).row),
    );
  }

  /// A fix for the owner: [line] in the report, and an audit entry
  /// [action] on [entity] [entityId] with [details].
  void note(
    String action,
    String entity,
    String entityId,
    Map<String, Object?> details,
    String line,
  ) {
    lines.add(line);
    _notes.add((action, entity, entityId, details, line));
  }

  /// The audit entries, then the cloud's rows first in the queue.
  Future<void> finish(String deviceId) async {
    for (final (action, entity, entityId, details, line) in _notes) {
      final row = await _db
          .into(_db.auditLog)
          .insertReturning(
            AuditLogCompanion.insert(
              id: Value(const Uuid().v4()),
              createdAt: Value(now),
              updatedAt: Value(now),
              deviceId: Value(deviceId),
              at: now,
              operationId: _operation,
              userId: Value(by),
              action: action,
              entity: entity,
              entityId: entityId,
              beforeJson: const Value(null),
              afterJson: jsonEncode({...details, 'line': line}),
            ),
          );
      await _store.enqueue(
        'audit_log',
        row.id,
        jsonEncode(row.toJson(serializer: auditJsonSerializer)),
        now,
      );
    }
    await _store.putFirst(_first);
  }
}
