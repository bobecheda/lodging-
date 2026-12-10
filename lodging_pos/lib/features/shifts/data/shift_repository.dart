import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/audit/audit_writer.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/database/database.dart';
import '../../../core/settings/setting_defaults.dart';
import '../../payments/domain/payment_rules.dart';
import '../domain/drawer.dart';
import '../domain/shift.dart';
import '../domain/shift_close.dart';
import '../domain/shift_rules.dart';

/// A shift is already open on this device (at most one; see the
/// `shifts_one_open_per_device` index).
class ShiftAlreadyOpen implements Exception {
  const ShiftAlreadyOpen(this.shift);
  final OpenShift shift;

  @override
  String toString() => 'A shift is already open by ${shift.userName}';
}

/// A shift can't be closed now, or the count or note isn't right;
/// [message] says why.
class ShiftCloseRefused implements Exception {
  const ShiftCloseRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// No count of the drawer yet: the supervisor or owner counts the starting
/// cash before the first shift (`drawer.start`).
class NoStartingCash implements Exception {
  const NoStartingCash();

  @override
  String toString() =>
      'The starting cash isn’t counted yet. Ask the supervisor.';
}

/// A drawer count can't be saved; [message] says why.
class DrawerRefused implements Exception {
  const DrawerRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What a count at close did.
sealed class CountResult {
  const CountResult();
}

/// The count matched (first time or on the recount): the shift is closed.
final class CountClosed extends CountResult {
  const CountClosed(this.figures);
  final CloseFigures figures;
}

/// The first count didn't match; it's saved. Count once more.
final class CountAgain extends CountResult {
  const CountAgain();
}

/// The recount didn't match either; it's saved. Give a reason to close.
final class ReasonNeeded extends CountResult {
  const ReasonNeeded();
}

/// The shift open on this desk, as the Cash page's On shift card shows it
/// (v2 PR 7a): who, since when, the float and what it has taken. Only for
/// [Permission.viewShiftTotals].
final class OnShift {
  const OnShift({
    required this.shift,
    required this.user,
    required this.cashTaken,
    required this.mpesa,
  });

  final OpenShift shift;
  final UserAccount user;

  /// Net cash and net M-Pesa so far, voided ones left out.
  final int cashTaken;
  final int mpesa;
}

/// The domain's [drawerChain] (the repository's method of the same name
/// hides it inside the class).
List<ChainEntry> _chainOf({
  required List<ChainShift> shifts,
  required List<DrawerStartRecord> starts,
  required List<DrawerCountRecord> counts,
}) => drawerChain(shifts: shifts, starts: starts, counts: counts);

class ShiftRepository {
  ShiftRepository(this._db, this._audit);

  final AppDatabase _db;
  final AuditWriter _audit;

  /// The shift taking money on this desk; null when none. A shift open
  /// after a restore ([afterRestoreShifts]) is not it.
  Future<OpenShift?> openShiftOnThisDevice() async {
    final deviceId = await _db.deviceId();
    final query =
        _db.select(_db.shifts).join([
          innerJoin(_db.users, _db.users.id.equalsExp(_db.shifts.userId)),
        ])..where(
          _db.shifts.status.equals('open') &
              _db.shifts.afterRestore.equals(false) &
              _db.shifts.deviceId.equals(deviceId),
        );
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return _toOpenShift(row.readTable(_db.shifts), row.readTable(_db.users));
  }

  /// Shifts left open when a restore was caught up, beside the one taking
  /// money (story/desk-db-guards-4), oldest first: they take no money, and
  /// a supervisor closes each with a count. Needs
  /// [Permission.viewShiftTotals].
  Future<List<OpenShift>> afterRestoreShifts(UserAccount user) async {
    requirePermission(user, Permission.viewShiftTotals);
    final rows =
        await (_db.select(_db.shifts).join([
                innerJoin(_db.users, _db.users.id.equalsExp(_db.shifts.userId)),
              ])
              ..where(
                _db.shifts.status.equals('open') &
                    _db.shifts.afterRestore.equals(true),
              )
              ..orderBy([OrderingTerm.asc(_db.shifts.openedAt)]))
            .get();
    return [
      for (final r in rows)
        _toOpenShift(r.readTable(_db.shifts), r.readTable(_db.users)),
    ];
  }

  /// Closed shifts whose count the drawer starts again from: not those
  /// closed after a restore.
  Future<List<ShiftRow>> _anchorCloses() =>
      (_db.select(_db.shifts)..where(
            (s) => s.status.equals('closed') & s.afterRestore.equals(false),
          ))
          .get();

  // ── The drawer (Story B) ─────────────────────────────────────────────

  /// Every count the drawer's balance starts again from: the drawer's own
  /// counts, then closing counts (a close wins a tie: a count during a
  /// shift comes before its close).
  Future<List<DrawerAnchor>> anchors() async => [
    for (final d in await _db.select(_db.drawerEvents).get())
      DrawerAnchor(
        id: d.id,
        kind: AnchorKind.values.byName(d.kind),
        at: d.countedAt,
        counted: d.counted,
        removed: d.removed,
      ),
    for (final s in await _anchorCloses())
      DrawerAnchor(
        id: s.id,
        kind: AnchorKind.close,
        at: s.closedAt!,
        counted: s.countedCash!,
      ),
  ];

  /// Whether the drawer has been counted at least once.
  Future<bool> drawerStarted() async => (await anchors()).isNotEmpty;

  /// What the drawer should hold now (null before the starting cash):
  /// - no shift open: the last count;
  /// - a shift open: its float plus its net cash, or, after a drawer check
  ///   or collection during it (B2), that count plus the shift's cash since.
  /// The close, checks and collections all count against it.
  Future<int?> expectedNow() async {
    final open = await openShiftOnThisDevice();
    if (open == null) return openingFloatFrom(await anchors())?.balance;
    return _expectedIn(open.id, open.openingFloat);
  }

  /// What shift [shiftId]'s drawer should hold: its [float] plus its net
  /// cash, or its last count during it plus the cash since.
  Future<int> _expectedIn(String shiftId, int float) async {
    final mid =
        await (_db.select(_db.drawerEvents)
              ..where((d) => d.shiftId.equals(shiftId))
              ..orderBy([(d) => OrderingTerm.desc(d.countedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (mid == null) {
      return float + (await takings(shiftId)).cash.net;
    }
    return expectedAt(
      anchor: DrawerAnchor(
        id: mid.id,
        kind: AnchorKind.values.byName(mid.kind),
        at: mid.countedAt,
        counted: mid.counted,
        removed: mid.removed,
      ),
      moves: await _shiftCashMoves(shiftId),
      at: _audit.now(),
    );
  }

  /// [shiftId]'s cash in (+) and out (−), voided ones left out.
  Future<List<CashMove>> _shiftCashMoves(String shiftId) async {
    final voided = {
      for (final v in await _db.select(_db.voids).get())
        (v.targetType, v.targetId),
    };
    return [
      for (final p
          in await (_db.select(_db.payments)..where(
                (p) => p.shiftId.equals(shiftId) & p.method.equals('cash'),
              ))
              .get())
        if (!voided.contains(('payment', p.id)))
          CashMove(at: p.receivedAt, amount: p.amount),
      for (final r
          in await (_db.select(_db.refunds)..where(
                (r) => r.shiftId.equals(shiftId) & r.method.equals('cash'),
              ))
              .get())
        if (!voided.contains(('refund', r.id)))
          CashMove(at: r.paidAt!, amount: -r.amount),
    ];
  }

  /// Today's "Drawer should hold" (v2 PR 9a): the shared rule
  /// ([drawerHold]) over every count, named, and the open shift's float and
  /// cash; the phone computes it from the same rows, and it equals
  /// [expectedNow]. Needs [Permission.viewShiftTotals].
  Future<DrawerHold?> drawerHoldNow(UserAccount user) async {
    requirePermission(user, Permission.viewShiftTotals);
    final names = {
      for (final u in await _db.select(_db.users).get()) u.id: u.fullName,
    };
    final open = await openShiftOnThisDevice();
    return drawerHold(
      anchors: [
        for (final d in await _db.select(_db.drawerEvents).get())
          DrawerAnchor(
            id: d.id,
            kind: AnchorKind.values.byName(d.kind),
            at: d.countedAt,
            counted: d.counted,
            removed: d.removed,
            countedBy: names[d.countedBy] ?? '',
            shiftId: d.shiftId,
          ),
        for (final s in await _anchorCloses())
          DrawerAnchor(
            id: s.id,
            kind: AnchorKind.close,
            at: s.closedAt!,
            counted: s.countedCash!,
            countedBy: names[s.closedBy] ?? '',
          ),
      ],
      open: open == null
          ? null
          : OpenShiftCash(
              shiftId: open.id,
              float: open.openingFloat,
              moves: await _shiftCashMoves(open.id),
            ),
      now: _audit.now(),
    );
  }

  // The starting cash is counted through DrawerRepository.startDrawer, with
  // the receptionist's co-sign (v2 PR 7b).

  /// What the drawer should hold now. Needs [Permission.viewShiftTotals].
  Future<int?> drawerNow(UserAccount user) async {
    requirePermission(user, Permission.viewShiftTotals);
    return expectedNow();
  }

  /// The drawer's history, newest first. Needs
  /// [Permission.viewShiftTotals].
  Future<List<ChainEntry>> drawerChain(UserAccount user) async {
    requirePermission(user, Permission.viewShiftTotals);
    final names = {
      for (final u in await _db.select(_db.users).get()) u.id: u.fullName,
    };
    final money = await _closedShiftMoney();
    return _chainOf(
      shifts: [
        for (final s in await _db.select(_db.shifts).get())
          ChainShift(
            id: s.id,
            userName: names[s.userId] ?? '',
            userId: s.userId,
            openedAt: s.openedAt,
            openingFloat: s.openingFloat,
            closedAt: s.closedAt,
            expectedCash: s.expectedCash,
            firstCount: s.firstCount,
            counted: s.status == 'closed' ? s.countedCash : null,
            needsReview: s.needsReview,
            note: s.closeNote,
            closedByName: s.closedBy == null ? null : names[s.closedBy],
            expectedPaybill: s.expectedPaybill,
            cashTaken: s.closedAt == null ? null : money.cashTaken(s.id),
            voided: s.closedAt == null
                ? const VoidedAfterClose(cash: 0, paybill: 0)
                : money.voidedAfter(s.id, s.closedAt!),
            afterRestore: s.afterRestore,
          ),
      ],
      starts: [
        for (final d in await (_db.select(
          _db.drawerEvents,
        )..where((d) => d.kind.equals('start'))).get())
          DrawerStartRecord(
            id: d.id,
            at: d.countedAt,
            counted: d.counted,
            by: names[d.countedBy] ?? '',
            present: names[await _startPresent(d.id)],
          ),
      ],
      counts: [
        for (final d in await (_db.select(
          _db.drawerEvents,
        )..where((d) => d.kind.isNotValue('start'))).get())
          DrawerCountRecord(
            id: d.id,
            kind: DrawerCountKind.values.byName(d.kind),
            at: d.countedAt,
            expected: d.expected!,
            firstCount: d.firstCount ?? d.counted,
            counted: d.counted,
            removed: d.removed,
            needsReview: d.needsReview,
            note: d.note,
            by: names[d.countedBy] ?? '',
            present: names[d.presentUser] ?? '',
          ),
      ],
    );
  }

  /// Who co-signed the starting cash [startId], from its `drawer.start`
  /// audit entry (v2 PR 7b, decision 5), or null.
  Future<String?> _startPresent(String startId) async {
    final entry =
        await (_db.select(_db.auditLog)..where(
              (a) =>
                  a.action.equals('drawer.start') &
                  a.entity.equals('drawer_events') &
                  a.entityId.equals(startId),
            ))
            .getSingleOrNull();
    if (entry == null) return null;
    final json = jsonDecode(entry.afterJson);
    return json is Map ? json['cosigned_by'] as String? : null;
  }

  /// [drawerChain], watched.
  Stream<List<ChainEntry>> watchDrawerChain(UserAccount user) {
    requirePermission(user, Permission.viewShiftTotals);
    return _db
        .customSelect(
          // Its own SQL text: drift shares one stream between watches with
          // the same SQL (whatever their readsFrom).
          'SELECT 1 AS watch_drawer_chain',
          readsFrom: {
            _db.shifts,
            _db.drawerEvents,
            _db.users,
            _db.cashReviews,
            // A void after a close shows beside it.
            _db.voids,
            _db.payments,
            _db.refunds,
          },
        )
        .watch()
        .asyncMap((_) => drawerChain(user));
  }

  /// Every shift's payments, paid refunds and voids, read once for the
  /// chain.
  Future<_ShiftMoney> _closedShiftMoney() async => _ShiftMoney(
    payments: await _db.select(_db.payments).get(),
    refunds: await (_db.select(
      _db.refunds,
    )..where((r) => r.shiftId.isNotNull())).get(),
    voids: await _db.select(_db.voids).get(),
  );

  /// The shift open on this desk, for the Cash page's On shift card; null
  /// when none. Needs [Permission.viewShiftTotals].
  Future<OnShift?> onShift(UserAccount user) async {
    requirePermission(user, Permission.viewShiftTotals);
    final open = await openShiftOnThisDevice();
    if (open == null) return null;
    final u = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(open.userId))).getSingle();
    final t = await takings(open.id);
    return OnShift(
      shift: open,
      user: UserAccount(
        id: u.id,
        fullName: u.fullName,
        username: u.username,
        role: Role.parse(u.role),
        isActive: u.isActive,
        mustChangePassword: u.mustChangePassword,
      ),
      cashTaken: t.cash.net,
      mpesa: t.paybill.net,
    );
  }

  /// A shift's takings so far, for those who may see them (the resume
  /// card, the review). Needs [Permission.viewShiftTotals].
  Future<ShiftTakings> shiftFigures(UserAccount user, String shiftId) async {
    requirePermission(user, Permission.viewShiftTotals);
    return takings(shiftId);
  }

  /// The count tolerance in KES, owner only (`setCashRules`,
  /// `settings.update`).
  Future<void> setCountTolerance(UserAccount user, int kes) async {
    requirePermission(user, Permission.setCashRules);
    if (kes < 0) throw ArgumentError('The tolerance cannot be negative.');
    const key = SettingKeys.shiftCountTolerance;
    final stored = await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    await _audit.writeWithAudit(
      action: 'settings.update',
      userId: user.id,
      body: (w) async {
        if (stored != null) {
          await w.update(
            _db.settings,
            key,
            SettingsCompanion(value: Value('$kes'), updatedBy: Value(user.id)),
          );
        } else {
          await w.insert(
            _db.settings,
            SettingsCompanion.insert(
              key: key,
              value: '$kes',
              updatedBy: Value(user.id),
            ),
          );
        }
      },
    );
  }

  Future<int> _tolerance() async {
    const key = SettingKeys.shiftCountTolerance;
    final stored = await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return int.tryParse(stored?.value ?? settingDefaults[key]!) ?? 0;
  }

  /// Opens a shift for [user] (`shift.open`). The float is the drawer's
  /// balance at the last count, never typed; before the starting cash is
  /// counted, throws [NoStartingCash].
  Future<OpenShift> openShift({required UserAccount user}) async {
    requirePermission(user, Permission.openShift);
    final row = await _audit.writeWithAudit(
      action: 'shift.open',
      userId: user.id,
      body: (w) async {
        final existing = await openShiftOnThisDevice();
        if (existing != null) throw ShiftAlreadyOpen(existing);
        final anchor = openingFloatFrom(await anchors());
        if (anchor == null) throw const NoStartingCash();
        return w.insert(
          _db.shifts,
          ShiftsCompanion.insert(
            userId: user.id,
            openedAt: w.now,
            openingFloat: anchor.balance,
            status: 'open',
            openedFrom: Value(anchor.id),
          ),
        );
      },
    );
    return OpenShift(
      id: row.id,
      userId: user.id,
      userName: user.fullName,
      openedAt: row.openedAt,
      openingFloat: row.openingFloat,
    );
  }

  /// What [shiftId] has taken so far: payments received and refunds paid
  /// out in it, voided ones excluded.
  Future<ShiftTakings> takings(String shiftId) async {
    final payments = await (_db.select(
      _db.payments,
    )..where((p) => p.shiftId.equals(shiftId))).get();
    // Only paid refunds carry the shift that paid them.
    final payouts = await (_db.select(
      _db.refunds,
    )..where((r) => r.shiftId.equals(shiftId))).get();
    final voids =
        await (_db.select(_db.voids)..where(
              (v) => v.targetId.isIn([
                for (final p in payments) p.id,
                for (final r in payouts) r.id,
              ]),
            ))
            .get();
    Set<String> voided(String type) => {
      for (final v in voids)
        if (v.targetType == type) v.targetId,
    };
    return takingsFrom(
      payments: [
        for (final p in payments)
          (id: p.id, amount: p.amount, method: PaymentMethod.parse(p.method)),
      ],
      refundPayouts: [
        for (final r in payouts)
          (id: r.id, amount: r.amount, method: PaymentMethod.parse(r.method!)),
      ],
      voidedPaymentIds: voided('payment'),
      voidedRefundIds: voided('refund'),
    );
  }

  // ── Closing: the blind count (FD-11, Story B) ──────────────────────────

  Future<ShiftRow> _closable(UserAccount user, String shiftId) async {
    final shift = await (_db.select(
      _db.shifts,
    )..where((s) => s.id.equals(shiftId))).getSingle();
    // Open after a restore (guards-4): a supervisor's to close, even for
    // its own user.
    if (shift.afterRestore) {
      requirePermission(user, Permission.closeOtherShifts);
    } else if (!mayCloseShift(user, shiftUserId: shift.userId)) {
      throw NotPermitted(
        shift.userId == user.id
            ? Permission.closeShift
            : Permission.closeOtherShifts,
      );
    }
    if (shift.status != 'open') {
      throw const ShiftCloseRefused('This shift is already closed.');
    }
    return shift;
  }

  /// Where [shiftId]'s close is: the first count, the recount or the
  /// reason. Read from the shift, so leaving and coming back never gives
  /// another try.
  Future<CountStage> countStageOf(String shiftId) async {
    final s = await (_db.select(
      _db.shifts,
    )..where((s) => s.id.equals(shiftId))).getSingle();
    return countStage(firstCount: s.firstCount, recount: s.countedCash);
  }

  /// One blind count of [shiftId]'s drawer by [user]. Matching closes the
  /// shift (`shift.close`); not matching saves it (`shift.count_mismatch`)
  /// and asks once more, then for a reason ([closeWithReason]). The counter
  /// learns only which of the three it is. Throws [NotPermitted] or
  /// [ShiftCloseRefused].
  Future<CountResult> submitCount(
    UserAccount user,
    String shiftId,
    int count,
  ) async {
    if (countError(count) case final problem?) {
      throw ShiftCloseRefused(problem);
    }
    final shift = await _closable(user, shiftId);
    final stage = countStage(
      firstCount: shift.firstCount,
      recount: shift.countedCash,
    );
    if (stage == CountStage.reason) {
      throw const ShiftCloseRefused(reasonNeededMessage);
    }
    final figures = await _figures(
      shift,
      firstCount: shift.firstCount ?? count,
      counted: count,
    );
    if (countMatches(
      count,
      expected: figures.expectedCash,
      tolerance: await _tolerance(),
    )) {
      return CountClosed(
        await _close(user, shiftId, figures, needsReview: false, note: null),
      );
    }
    await _audit.writeWithAudit(
      action: 'shift.count_mismatch',
      userId: user.id,
      body: (w) => w.update(
        _db.shifts,
        shiftId,
        stage == CountStage.first
            ? ShiftsCompanion(firstCount: Value(count))
            : ShiftsCompanion(countedCash: Value(count)),
      ),
    );
    return stage == CountStage.first
        ? const CountAgain()
        : const ReasonNeeded();
  }

  /// Closes [shiftId] after two counts that didn't match, with [reason]
  /// (required): the close needs review. BR-12 is never blocked. Throws
  /// [NotPermitted] or [ShiftCloseRefused].
  Future<CloseFigures> closeWithReason(
    UserAccount user,
    String shiftId,
    String reason,
  ) async {
    final shift = await _closable(user, shiftId);
    if (countStage(firstCount: shift.firstCount, recount: shift.countedCash) !=
        CountStage.reason) {
      throw const ShiftCloseRefused('Count the cash first.');
    }
    if (closeReasonError(reason) case final problem?) {
      throw ShiftCloseRefused(problem);
    }
    return _close(
      user,
      shiftId,
      await _figures(
        shift,
        firstCount: shift.firstCount!,
        counted: shift.countedCash!,
      ),
      needsReview: true,
      note: reason.trim(),
    );
  }

  /// A close's figures: expected cash from the drawer's ledger (its latest
  /// count, a check mid-shift included, plus the cash since), M-Pesa from
  /// the shift's own takings. A shift open after a restore: its own float
  /// and cash.
  Future<CloseFigures> _figures(
    ShiftRow shift, {
    required int firstCount,
    required int counted,
  }) async => CloseFigures(
    expectedCash: shift.afterRestore
        ? await _expectedIn(shift.id, shift.openingFloat)
        : (await expectedNow())!,
    expectedPaybill: (await takings(shift.id)).expectedPaybill,
    firstCount: firstCount,
    counted: counted,
  );

  Future<CloseFigures> _close(
    UserAccount user,
    String shiftId,
    CloseFigures figures, {
    required bool needsReview,
    required String? note,
  }) => _audit.writeWithAudit(
    action: 'shift.close',
    userId: user.id,
    body: (w) async {
      final shift = await _closable(user, shiftId);
      await w.update(
        _db.shifts,
        shift.id,
        ShiftsCompanion(
          status: const Value('closed'),
          closedAt: Value(w.now),
          expectedCash: Value(figures.expectedCash),
          expectedPaybill: Value(figures.expectedPaybill),
          firstCount: Value(figures.firstCount),
          countedCash: Value(figures.counted),
          variance: Value(figures.variance),
          closeNote: Value(note),
          closedBy: Value(user.id),
          // A shift closed after a restore always goes to review.
          needsReview: Value(needsReview || shift.afterRestore),
        ),
      );
      return figures;
    },
  );

  /// The shift with [id], as an open shift (for the close screen).
  Future<OpenShift?> openShiftById(String id) async {
    final row =
        await (_db.select(_db.shifts).join([
              innerJoin(_db.users, _db.users.id.equalsExp(_db.shifts.userId)),
            ])..where(
              _db.shifts.id.equals(id) & _db.shifts.status.equals('open'),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return _toOpenShift(row.readTable(_db.shifts), row.readTable(_db.users));
  }

  static OpenShift _toOpenShift(ShiftRow shift, UserRow user) => OpenShift(
    id: shift.id,
    userId: shift.userId,
    userName: user.fullName,
    openedAt: shift.openedAt,
    openingFloat: shift.openingFloat,
  );
}

/// Payments, paid refunds and voids, for each closed shift in the chain.
final class _ShiftMoney {
  _ShiftMoney({
    required List<PaymentRow> payments,
    required List<RefundRow> refunds,
    required List<VoidRow> voids,
  }) : _payments = _byShift(payments, (p) => p.shiftId),
       _refunds = _byShift(refunds, (r) => r.shiftId!),
       _voidedAt = {
         for (final v in voids) (v.targetType, v.targetId): v.voidedAt,
       };

  final Map<String, List<PaymentRow>> _payments;
  final Map<String, List<RefundRow>> _refunds;
  final Map<(String, String), DateTime> _voidedAt;

  static Map<String, List<T>> _byShift<T>(
    List<T> rows,
    String Function(T) shift,
  ) {
    final out = <String, List<T>>{};
    for (final r in rows) {
      (out[shift(r)] ??= []).add(r);
    }
    return out;
  }

  /// Net cash taken: cash payments less cash refunds paid out, voided ones
  /// left out.
  int cashTaken(String shiftId) => takingsFrom(
    payments: [
      for (final p in _payments[shiftId] ?? const <PaymentRow>[])
        (id: p.id, amount: p.amount, method: PaymentMethod.parse(p.method)),
    ],
    refundPayouts: [
      for (final r in _refunds[shiftId] ?? const <RefundRow>[])
        (id: r.id, amount: r.amount, method: PaymentMethod.parse(r.method!)),
    ],
    voidedPaymentIds: {
      for (final (type, id) in _voidedAt.keys)
        if (type == 'payment') id,
    },
    voidedRefundIds: {
      for (final (type, id) in _voidedAt.keys)
        if (type == 'refund') id,
    },
  ).cash.net;

  VoidedAfterClose voidedAfter(String shiftId, DateTime closedAt) =>
      voidedAfterClose(
        closedAt: closedAt,
        payments: [
          for (final p in _payments[shiftId] ?? const <PaymentRow>[])
            (id: p.id, amount: p.amount, method: PaymentMethod.parse(p.method)),
        ],
        voidedAt: {
          for (final p in _payments[shiftId] ?? const <PaymentRow>[])
            p.id: ?_voidedAt[('payment', p.id)],
        },
      );
}
