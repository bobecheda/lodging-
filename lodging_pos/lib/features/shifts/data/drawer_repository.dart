import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/audit/audit_writer.dart';
import '../../../core/auth/password_hasher.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/settings/setting_defaults.dart';
import '../domain/drawer.dart';
import '../domain/shift_close.dart';
import 'shift_repository.dart';

/// The saved count, for the collector's figures.
export '../../../core/database/database.dart' show DrawerEventRow;

/// The receptionist's co-sign was refused; [message] says why. Never says
/// any figure.
class CosignRefused implements Exception {
  const CosignRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Proof that [presentUserId] co-signed, with their own password, for
/// [counterId]'s count. Only [DrawerRepository.cosign] makes one (the
/// constructor is private to this library), and each is used once.
final class CosignToken {
  CosignToken._({
    required this.counterId,
    required this.presentUserId,
    required this.issuedAt,
    required this.forStart,
  });

  final String id = const Uuid().v4();
  final String counterId;
  final String presentUserId;

  /// For the starting cash (a receptionist's co-sign, decision 5), not a
  /// check or collection.
  final bool forStart;

  /// UTC.
  final DateTime issuedAt;
}

/// What a drawer count's submission did; the counter learns only this.
enum DrawerCountStep {
  /// It matched: save it (a collection asks what is taken away first).
  matched,

  /// A first count that missed: count again.
  countAgain,

  /// A recount that missed too: say why.
  reasonNeeded,
}

/// Drawer checks and weekly collections (Story B2) by the supervisor or the
/// owner, on the desk, with the receptionist present: they co-sign with
/// their own password first (a wrong one is refused and audited,
/// `drawer.cosign_failed`). The count is blind, as at close: one recount,
/// then a reason; a gap is recorded needing review. A collection then takes
/// away an amount no more than counted. Each count is a new anchor of the
/// drawer's ledger, so the next float follows. Audited `drawer.check` and
/// `drawer.collect`, with both names on the row.
class DrawerRepository {
  DrawerRepository(this._db, this._audit, this._hasher, this._clock)
    : _shifts = ShiftRepository(_db, _audit);

  final AppDatabase _db;
  final AuditWriter _audit;
  final PasswordHasher _hasher;
  final Clock _clock;
  final ShiftRepository _shifts;

  /// Co-signs last this long.
  static const cosignValidFor = Duration(minutes: 30);

  final _used = <String>{};

  static Permission _permissionFor(DrawerCountKind kind) => switch (kind) {
    DrawerCountKind.check => Permission.checkDrawer,
    DrawerCountKind.collect => Permission.collectCash,
  };

  UserAccount _account(UserRow u) => UserAccount(
    id: u.id,
    fullName: u.fullName,
    username: u.username,
    role: Role.parse(u.role),
    isActive: u.isActive,
    mustChangePassword: u.mustChangePassword,
  );

  /// Who must be present: the user of the shift open on this desk, or null
  /// when none is open (then [peopleWhoMayBePresent] are offered).
  Future<UserAccount?> presentForCount() async {
    final open = await _shifts.openShiftOnThisDevice();
    if (open == null) return null;
    return _account(
      await (_db.select(
        _db.users,
      )..where((u) => u.id.equals(open.userId))).getSingle(),
    );
  }

  /// With no shift open: the active desk staff other than [counter].
  Future<List<UserAccount>> peopleWhoMayBePresent(UserAccount counter) async =>
      [
        for (final u in await (_db.select(
          _db.users,
        )..orderBy([(u) => OrderingTerm.asc(u.fullName)])).get())
          if (u.id != counter.id && can(_account(u), Permission.openShift))
            _account(u),
      ];

  /// Who may co-sign the starting cash (decision 5): the active
  /// receptionists. With none, the supervisor or owner counts it alone.
  Future<List<UserAccount>> startCosigners() async => [
    for (final u in await (_db.select(
      _db.users,
    )..orderBy([(u) => OrderingTerm.asc(u.fullName)])).get())
      if (can(_account(u), Permission.cosignStartingCash)) _account(u),
  ];

  /// [presentUserId] co-signs [counter]'s count with their own [password]:
  /// a check or collection, or with [forStart] the starting cash (an active
  /// receptionist only). Throws [NotPermitted] (the counter may neither
  /// check nor collect) or [CosignRefused]; a wrong password is audited
  /// (`drawer.cosign_failed`).
  Future<CosignToken> cosign(
    UserAccount counter, {
    required String presentUserId,
    required String password,
    bool forStart = false,
  }) async {
    if (!can(counter, Permission.checkDrawer) &&
        !can(counter, Permission.collectCash)) {
      throw const NotPermitted(Permission.checkDrawer);
    }
    if (forStart && !can(counter, Permission.checkDrawer)) {
      throw const NotPermitted(Permission.checkDrawer);
    }
    if (presentUserId == counter.id) {
      throw const CosignRefused('The person present can’t be the counter.');
    }
    if (!forStart) {
      final open = await _shifts.openShiftOnThisDevice();
      if (open != null && open.userId != presentUserId) {
        final first = open.userName.trim().split(RegExp(r'\s+')).first;
        throw CosignRefused('$first is on shift: $first confirms.');
      }
    }
    final row = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(presentUserId))).getSingleOrNull();
    final may = forStart ? Permission.cosignStartingCash : Permission.openShift;
    if (row == null || !can(_account(row), may)) {
      throw const CosignRefused('Choose who is at the desk.');
    }
    if (!await _hasher.verify(password, row.passwordHash)) {
      await _audit.recordEvent(
        action: 'drawer.cosign_failed',
        userId: counter.id,
        entity: 'users',
        entityId: presentUserId,
      );
      throw const CosignRefused('That password isn’t right.');
    }
    return CosignToken._(
      counterId: counter.id,
      presentUserId: presentUserId,
      issuedAt: _clock.now(),
      forStart: forStart,
    );
  }

  void _requireToken(
    UserAccount counter,
    CosignToken token, {
    bool forStart = false,
  }) {
    if (token.counterId != counter.id ||
        token.forStart != forStart ||
        _used.contains(token.id) ||
        _clock.now().difference(token.issuedAt) > cosignValidFor) {
      throw const CosignRefused('They need to confirm again.');
    }
  }

  /// The starting cash, counted once before the first shift by the
  /// supervisor or owner (`drawer.start`). With an active receptionist,
  /// [token] is her co-sign ([cosign] with `forStart`), and she is named in
  /// the audit entry ([startPresentKey]; the start row itself can't name
  /// anyone present). One count, no recount: there is nothing to compare
  /// it with. Throws [NotPermitted], [CosignRefused] or [DrawerRefused].
  Future<void> startDrawer(
    UserAccount user, {
    required int counted,
    CosignToken? token,
  }) async {
    requirePermission(user, Permission.checkDrawer);
    if (countError(counted) case final problem?) throw DrawerRefused(problem);
    if (await _shifts.drawerStarted()) throw const DrawerRefused(startedTwice);
    if ((await startCosigners()).isNotEmpty || token != null) {
      if (token == null) {
        throw const CosignRefused('Choose who is at the desk.');
      }
      _requireToken(user, token, forStart: true);
    }
    await _audit.writeWithAudit(
      action: 'drawer.start',
      userId: user.id,
      body: (w) async {
        if (await _shifts.drawerStarted()) {
          throw const DrawerRefused(startedTwice);
        }
        await w.insert(
          _db.drawerEvents,
          DrawerEventsCompanion.insert(
            kind: 'start',
            countedBy: user.id,
            counted: counted,
            countedAt: w.now,
          ),
          auditNote: {if (token != null) startPresentKey: token.presentUserId},
        );
      },
    );
    if (token != null) _used.add(token.id);
  }

  /// A second starting cash is refused with this.
  static const startedTwice = 'The starting cash is already counted.';

  /// The `drawer.start` audit entry's key for the co-signing receptionist.
  static const startPresentKey = 'cosigned_by';

  /// A drawer count that missed and was left unfinished since the drawer's
  /// last count (decision 6): the next count resumes at its recount or
  /// reason. Read from the `drawer.count_mismatch` audit entries.
  Future<PendingDrawerCount?> pendingCount() async {
    // In the order written here (SQLite's rowid), not by the clock.
    final rows = await _db
        .customSelect(
          'SELECT rowid AS seq, action, after_json FROM audit_log '
          'WHERE action IN (?, ?, ?, ?, ?)',
          variables: [
            for (final a in [..._anchorActions, 'drawer.count_mismatch'])
              Variable<String>(a),
          ],
          readsFrom: {_db.auditLog},
        )
        .get();
    int? last;
    final misses = <({int order, int count})>[];
    for (final r in rows) {
      final seq = r.read<int>('seq');
      if (_anchorActions.contains(r.read<String>('action'))) {
        if (last == null || seq > last) last = seq;
      } else if (_missCount(r.read<String>('after_json')) case final c?) {
        misses.add((order: seq, count: c));
      }
    }
    return pendingDrawerCount(lastAnchor: last, misses: misses);
  }

  /// Every count the drawer's balance starts again from.
  static const _anchorActions = [
    'drawer.start',
    'drawer.check',
    'drawer.collect',
    'shift.close',
  ];

  static int? _missCount(String json) {
    final m = jsonDecode(json);
    if (m is! Map) return null;
    // `first_count` before v2 PR 7b.
    final c = m['count'] ?? m['first_count'];
    return c is int ? c : null;
  }

  Future<int> _tolerance() async {
    const key = SettingKeys.shiftCountTolerance;
    final stored = await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return int.tryParse(stored?.value ?? settingDefaults[key]!) ?? 0;
  }

  /// One blind count of the drawer: the first count, or the recount when a
  /// first count already missed since the last count (even from a screen
  /// that was left, [pendingCount]). A miss is audited at once
  /// (`drawer.count_mismatch`, with the count and its stage), so leaving
  /// never gives a fresh first count. After two misses it asks for the
  /// reason ([DrawerCountProblem]). The counter learns only the step.
  Future<DrawerCountStep> submitCount(
    UserAccount counter,
    CosignToken token,
    int count,
  ) async {
    _requireToken(counter, token);
    final expected = await _shifts.expectedNow();
    if (expected == null) throw const NoStartingCash();
    if (countError(count) case final p?) throw DrawerCountProblem(p);
    final pending = await pendingCount();
    if (pending?.stage == DrawerStage.reason) {
      throw const DrawerCountProblem(drawerReasonMessage);
    }
    final matches = countMatches(
      count,
      expected: expected,
      tolerance: await _tolerance(),
    );
    if (matches) return DrawerCountStep.matched;
    await _audit.recordEvent(
      action: 'drawer.count_mismatch',
      userId: counter.id,
      entity: 'users',
      entityId: token.presentUserId,
      details: {'count': count, 'stage': pending == null ? 'first' : 'recount'},
    );
    return pending == null
        ? DrawerCountStep.countAgain
        : DrawerCountStep.reasonNeeded;
  }

  /// Records a check or a collection: [firstCount], the [recount] if the
  /// first didn't match, [note] if neither did (it then needs review), and
  /// for a collection the cash [removed] (0 up to what was counted). Throws
  /// [NotPermitted], [CosignRefused], [DrawerCountProblem],
  /// [DrawerRefused] or [NoStartingCash].
  Future<DrawerEventRow> recordCount(
    UserAccount counter,
    CosignToken token, {
    required DrawerCountKind kind,
    required int firstCount,
    int? recount,
    String? note,
    int removed = 0,
  }) async {
    requirePermission(counter, _permissionFor(kind));
    _requireToken(counter, token);
    // A miss already recorded stands (decision 6).
    if (await pendingCount() case final p?) {
      if (firstCount != p.firstCount) {
        throw const DrawerCountProblem(countAgainMessage);
      }
      if (p.recount case final r? when recount != r) {
        throw const DrawerCountProblem(drawerReasonMessage);
      }
    }
    final expected = await _shifts.expectedNow();
    if (expected == null) throw const NoStartingCash();
    final count = drawerCountOf(
      expected: expected,
      firstCount: firstCount,
      recount: recount,
      note: note,
      tolerance: await _tolerance(),
    );
    switch (kind) {
      case DrawerCountKind.collect:
        if (removedError(removed, counted: count.counted) case final p?) {
          throw DrawerRefused(p);
        }
      case DrawerCountKind.check:
        if (removed != 0) {
          throw const DrawerRefused('A check takes nothing away.');
        }
    }
    final open = await _shifts.openShiftOnThisDevice();
    if (open != null && open.userId != token.presentUserId) {
      throw const CosignRefused('They need to confirm again.');
    }
    final row = await _audit.writeWithAudit(
      action: 'drawer.${kind.code}',
      userId: counter.id,
      body: (w) => w.insert(
        _db.drawerEvents,
        DrawerEventsCompanion.insert(
          kind: kind.code,
          countedBy: counter.id,
          presentUser: Value(token.presentUserId),
          shiftId: Value(open?.id),
          firstCount: Value(count.firstCount),
          counted: count.counted,
          expected: Value(expected),
          removed: Value(removed),
          note: Value(count.note),
          needsReview: Value(count.needsReview),
          countedAt: w.now,
        ),
      ),
    );
    _used.add(token.id);
    return row;
  }
}
