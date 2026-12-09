import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../core/auth/user_account.dart';
import '../../../core/clock/nairobi.dart';
import '../../payments/domain/payment_rules.dart';
import '../../shifts/domain/cash_page.dart';
import '../../shifts/domain/cash_review.dart';
import '../../shifts/domain/drawer.dart';
import '../../shifts/domain/shift_rules.dart';
import '../domain/owner_more.dart';
import 'owner_cloud.dart';
import 'owner_rows.dart';

/// The shift open at the desk, as the phone's On shift card shows it.
final class OwnerOnShift {
  const OwnerOnShift({
    required this.userName,
    required this.openedAt,
    required this.float,
    required this.cashTaken,
    required this.mpesa,
  });

  final String userName;

  /// UTC.
  final DateTime openedAt;
  final int float;

  /// Net cash and net M-Pesa so far, voided ones left out.
  final int cashTaken;
  final int mpesa;
}

/// More → Cash on the phone (v2 PR 9c): the desk's Cash page from the
/// cloud's rows.
final class OwnerCash {
  const OwnerCash({required this.page, required this.hold, this.onShift});

  final CashPageData page;

  /// What the drawer should hold now; null before the starting cash.
  final DrawerHold? hold;

  /// Null when no shift is open.
  final OwnerOnShift? onShift;
}

/// The phone's Cash (v2 PR 9c): the drawer's chain, its reviews and the
/// open shift, built from the cloud's rows with the desk's own rules
/// (`drawerChain`, `cashPageOf`, `drawerHold`, `takingsFrom`; checked equal
/// by `parity_test.dart`), and the owner's decision on a review, cloud-first
/// through `decide_cash_review`, the same record a desk makes.
class OwnerCashRepository {
  OwnerCashRepository(this._cloud);

  final OwnerCloud _cloud;

  static const _shiftColumns = [
    'id',
    'user_id',
    'status',
    'opened_at',
    'opening_float',
    'closed_at',
    'expected_cash',
    'expected_paybill',
    'first_count',
    'counted_cash',
    'needs_review',
    'close_note',
    'closed_by',
    'after_restore',
  ];

  static const _drawerColumns = [
    'id',
    'kind',
    'counted_at',
    'expected',
    'first_count',
    'counted',
    'removed',
    'counted_by',
    'present_user',
    'shift_id',
    'needs_review',
    'note',
  ];

  Future<Map<String, UserAccount>> _users() async => {
    for (final u in await _cloud.rows('users', [
      'id',
      'full_name',
      'username',
      'role',
      'is_active',
    ]))
      u.str('id'): UserAccount(
        id: u.str('id'),
        fullName: u.str('full_name'),
        username: u.str('username'),
        role: Role.parse(u.str('role')),
        isActive: u['is_active']! as bool,
        mustChangePassword: false,
      ),
  };

  /// Everything Cash shows, for [owner] at [now].
  Future<OwnerCash> load(UserAccount owner, DateTime now) async {
    final users = await _users();
    String name(String? id) => id == null ? '' : users[id]?.fullName ?? '';
    final shifts = await _cloud.rows('shifts', _shiftColumns);
    final events = await _cloud.rows('drawer_events', _drawerColumns);
    final reviews = await _cloud.rows('cash_reviews', [
      'target_type',
      'target_id',
      'decision',
      'reason',
      'decided_by',
      'decided_at',
      'device_id',
    ]);
    final deskIds = {
      for (final d in await _cloud.rows('desk_status', ['device_id']))
        d.str('device_id'),
    };
    final voids = await _cloud.rows('voids', [
      'target_type',
      'target_id',
      'voided_at',
    ]);
    final voidedAt = {
      for (final v in voids)
        (v.str('target_type'), v.str('target_id')): v.time('voided_at'),
    };
    final payments = await _cloud.rows('payments', [
      'id',
      'shift_id',
      'amount',
      'method',
      'received_at',
    ]);
    final payouts = [
      for (final r in await _cloud.rows('refunds', [
        'id',
        'shift_id',
        'amount',
        'method',
        'paid_at',
      ]))
        if (r.strOrNull('shift_id') != null && r.strOrNull('paid_at') != null)
          r,
    ];
    List<MoneyLine> lines(List<Map<String, Object?>> rows, String shiftId) => [
      for (final r in rows)
        if (r.str('shift_id') == shiftId)
          (
            id: r.str('id'),
            amount: r.integer('amount'),
            method: PaymentMethod.parse(r.str('method')),
          ),
    ];
    Set<String> voided(String type) => {
      for (final (t, id) in voidedAt.keys)
        if (t == type) id,
    };
    ShiftTakings takings(String shiftId) => takingsFrom(
      payments: lines(payments, shiftId),
      refundPayouts: lines(payouts, shiftId),
      voidedPaymentIds: voided('payment'),
      voidedRefundIds: voided('refund'),
    );

    // Who co-signed the starting cash: its `drawer.start` audit entry.
    final startIds = [
      for (final d in events)
        if (d.str('kind') == 'start') d.str('id'),
    ];
    final present = startIds.isEmpty
        ? const <String, String>{}
        : {
            for (final a in await _cloud.rows(
              'audit_log',
              ['entity_id', 'action', 'after_json'],
              where: [
                InList('entity', auditDetailEntities.toList()),
                const Eq('entity', 'drawer_events'),
                const Eq('action', 'drawer.start'),
                InList('entity_id', startIds),
              ],
            ))
              a.str('entity_id'): ?_cosignedBy(a.strOrNull('after_json')),
          };

    final chain = drawerChain(
      shifts: [
        for (final s in shifts)
          if (s.str('status') == 'closed')
            ChainShift(
              id: s.str('id'),
              userName: name(s.str('user_id')),
              userId: s.str('user_id'),
              openedAt: s.time('opened_at'),
              openingFloat: s.integer('opening_float'),
              closedAt: s.time('closed_at'),
              expectedCash: s.integer('expected_cash'),
              firstCount: s.integer('first_count'),
              counted: s.integer('counted_cash'),
              needsReview: s['needs_review']! as bool,
              note: s.strOrNull('close_note'),
              closedByName: switch (s.strOrNull('closed_by')) {
                final id? => name(id),
                null => null,
              },
              expectedPaybill: s.intOrNull('expected_paybill'),
              cashTaken: takings(s.str('id')).cash.net,
              voided: voidedAfterClose(
                closedAt: s.time('closed_at'),
                payments: lines(payments, s.str('id')),
                voidedAt: {
                  for (final p in payments)
                    if (p.str('shift_id') == s.str('id'))
                      p.str('id'): ?voidedAt[('payment', p.str('id'))],
                },
              ),
              afterRestore: s['after_restore'] == true,
            )
          else
            ChainShift(
              id: s.str('id'),
              userName: name(s.str('user_id')),
              userId: s.str('user_id'),
              openedAt: s.time('opened_at'),
              openingFloat: s.integer('opening_float'),
              afterRestore: s['after_restore'] == true,
            ),
      ],
      starts: [
        for (final d in events)
          if (d.str('kind') == 'start')
            DrawerStartRecord(
              id: d.str('id'),
              at: d.time('counted_at'),
              counted: d.integer('counted'),
              by: name(d.str('counted_by')),
              present: switch (present[d.str('id')]) {
                final id? => users[id]?.fullName,
                null => null,
              },
            ),
      ],
      counts: [
        for (final d in events)
          if (d.str('kind') != 'start')
            DrawerCountRecord(
              id: d.str('id'),
              kind: DrawerCountKind.values.byName(d.str('kind')),
              at: d.time('counted_at'),
              expected: d.integer('expected'),
              firstCount: d.intOrNull('first_count') ?? d.integer('counted'),
              counted: d.integer('counted'),
              removed: d.integer('removed'),
              needsReview: d['needs_review']! as bool,
              note: d.strOrNull('note'),
              by: name(d.str('counted_by')),
              present: name(d.strOrNull('present_user')),
            ),
      ],
    );

    UserAccount? user(String? id) => id == null ? null : users[id];
    final targets = <String, ReviewTarget>{
      for (final s in shifts)
        if (s.str('status') == 'closed' && s['needs_review']! as bool)
          '${ReviewTargetKind.shift.code}:${s.str('id')}': ReviewTarget(
            kind: ReviewTargetKind.shift,
            id: s.str('id'),
            needsReview: true,
            named: [?user(s.str('user_id')), ?user(s.strOrNull('closed_by'))],
          ),
      for (final d in events)
        if (d['needs_review']! as bool)
          '${ReviewTargetKind.drawerEvent.code}:${d.str('id')}': ReviewTarget(
            kind: ReviewTargetKind.drawerEvent,
            id: d.str('id'),
            needsReview: true,
            named: [
              ?user(d.str('counted_by')),
              ?user(d.strOrNull('present_user')),
            ],
            counter: user(d.str('counted_by')),
          ),
    };
    final page = cashPageOf(
      chain: chain,
      decisions: {
        for (final r in reviews)
          '${r.str('target_type')}:${r.str('target_id')}': ReviewInfo(
            decision: ReviewDecision.parse(r.str('decision')),
            decidedBy: name(r.str('decided_by')),
            decidedAt: r.time('decided_at'),
            reason: r.strOrNull('reason'),
            onPhone: !deskIds.contains(r.str('device_id')),
          ),
      },
      targets: targets,
      by: owner,
    );

    // The shift taking money; one open after a restore takes none
    // (story/desk-db-guards-4).
    final open = [
      for (final s in shifts)
        if (s.str('status') == 'open' && s['after_restore'] != true) s,
    ]..sort((a, b) => b.time('opened_at').compareTo(a.time('opened_at')));
    final openShift = open.firstOrNull;
    final openTakings = openShift == null ? null : takings(openShift.str('id'));
    return OwnerCash(
      page: page,
      hold: drawerHold(
        anchors: [
          for (final d in events)
            DrawerAnchor(
              id: d.str('id'),
              kind: AnchorKind.values.byName(d.str('kind')),
              at: d.time('counted_at'),
              counted: d.integer('counted'),
              removed: d.integer('removed'),
              countedBy: name(d.str('counted_by')),
              shiftId: d.strOrNull('shift_id'),
            ),
          for (final s in shifts)
            if (s.str('status') == 'closed' && s['after_restore'] != true)
              DrawerAnchor(
                id: s.str('id'),
                kind: AnchorKind.close,
                at: s.time('closed_at'),
                counted: s.integer('counted_cash'),
                countedBy: name(s.strOrNull('closed_by')),
              ),
        ],
        open: openShift == null
            ? null
            : OpenShiftCash(
                shiftId: openShift.str('id'),
                float: openShift.integer('opening_float'),
                moves: [
                  for (final p in payments)
                    if (p.str('shift_id') == openShift.str('id') &&
                        p.str('method') == 'cash' &&
                        !voidedAt.containsKey(('payment', p.str('id'))))
                      CashMove(
                        at: p.time('received_at'),
                        amount: p.integer('amount'),
                      ),
                  for (final r in payouts)
                    if (r.str('shift_id') == openShift.str('id') &&
                        r.str('method') == 'cash' &&
                        !voidedAt.containsKey(('refund', r.str('id'))))
                      CashMove(
                        at: r.time('paid_at'),
                        amount: -r.integer('amount'),
                      ),
                ],
              ),
        now: now,
      ),
      onShift: openShift == null
          ? null
          : OwnerOnShift(
              userName: name(openShift.str('user_id')),
              openedAt: openShift.time('opened_at'),
              float: openShift.integer('opening_float'),
              cashTaken: openTakings!.cash.net,
              mpesa: openTakings.paybill.net,
            ),
    );
  }

  static String? _cosignedBy(String? afterJson) {
    if (afterJson == null || afterJson.isEmpty) return null;
    try {
      final json = jsonDecode(afterJson);
      return json is Map ? json['cosigned_by'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  /// The owner approves or rejects [item] ([reason] required to reject):
  /// the rules first, then the cloud (`decide_cash_review`, the server's
  /// time, this install's device id and its audit entry). Throws
  /// [CashReviewProblem] (with what to show), [OwnerCloudOffline] or
  /// [OwnerSignInRefused].
  Future<void> decide(
    UserAccount owner,
    ReviewItem item, {
    required bool approve,
    String? reason,
  }) async {
    final at = DateTime.parse(
      (await _cloud.rpc('server_time', const {}))! as String,
    ).toUtc();
    final users = await _users();
    final existing = await _cloud.rows(
      'cash_reviews',
      ['decision', 'decided_by', 'decided_at'],
      where: [Eq('target_type', item.kind.code), Eq('target_id', item.id)],
    );
    if (existing.firstOrNull case final d?) {
      throw CashReviewProblem(
        _decidedBy(
          users[d.str('decided_by')]?.fullName,
          d.time('decided_at'),
          approved: d.str('decision') == ReviewDecision.approved.code,
        ),
      );
    }
    final target = await _target(item, users);
    if (target == null) {
      throw const CashReviewProblem('Nothing to review here.');
    }
    final decision = approve
        ? ReviewDecision.approved
        : ReviewDecision.rejected;
    checkReview(target, by: owner, decision: decision, reason: reason);

    final id = const Uuid().v4();
    final device = await _cloud.deviceId();
    final stamp = at.toIso8601String();
    final why = approve ? null : reason!.trim();
    final row = {
      'id': id,
      'created_at': stamp,
      'updated_at': stamp,
      'device_id': device,
      'target_type': item.kind.code,
      'target_id': item.id,
      'decision': decision.code,
      'reason': why,
      'decided_by': owner.id,
      'decided_at': stamp,
    };
    final Object? answer;
    try {
      answer = await _cloud.rpc('decide_cash_review', {
        'p_id': id,
        'p_target_type': item.kind.code,
        'p_target_id': item.id,
        'p_decision': decision.code,
        'p_reason': why,
        'p_decided_by': owner.id,
        'p_at': stamp,
        'p_device_id': device,
        'p_audit': [
          {
            'id': const Uuid().v4(),
            'created_at': stamp,
            'updated_at': stamp,
            'device_id': device,
            'at': stamp,
            'operation_id': const Uuid().v4(),
            'user_id': owner.id,
            'action': reviewAction(item.kind, decision),
            'entity': 'cash_reviews',
            'entity_id': id,
            'before_json': null,
            'after_json': jsonEncode(row),
          },
        ],
      });
    } on OwnerCloudRefused catch (e) {
      throw CashReviewProblem(e.message);
    }
    final reply = answer is Map ? answer : const {};
    switch (reply['status']) {
      case 'decided':
        return;
      case 'already_decided':
        throw CashReviewProblem(
          _decidedBy(
            reply['decided_by_name'] as String?,
            DateTime.parse(reply['decided_at'] as String).toUtc(),
            approved: reply['decision'] == ReviewDecision.approved.code,
          ),
        );
      case 'missing':
        throw const CashReviewProblem('This isn’t in the cloud yet.');
      default:
        throw const CashReviewProblem('The cloud gave an unexpected answer.');
    }
  }

  /// What the rules need about [item], from the cloud's rows.
  Future<ReviewTarget?> _target(
    ReviewItem item,
    Map<String, UserAccount> users,
  ) async {
    UserAccount? user(String? id) => id == null ? null : users[id];
    switch (item.kind) {
      case ReviewTargetKind.shift:
        final s = (await _cloud.rows(
          'shifts',
          ['user_id', 'closed_by', 'needs_review'],
          where: [Eq('id', item.id), const Eq('status', 'closed')],
        )).firstOrNull;
        if (s == null) return null;
        return ReviewTarget(
          kind: item.kind,
          id: item.id,
          needsReview: s['needs_review']! as bool,
          named: [?user(s.str('user_id')), ?user(s.strOrNull('closed_by'))],
        );
      case ReviewTargetKind.drawerEvent:
        final d = (await _cloud.rows(
          'drawer_events',
          ['counted_by', 'present_user', 'needs_review'],
          where: [Eq('id', item.id)],
        )).firstOrNull;
        if (d == null) return null;
        return ReviewTarget(
          kind: item.kind,
          id: item.id,
          needsReview: d['needs_review']! as bool,
          named: [
            ?user(d.str('counted_by')),
            ?user(d.strOrNull('present_user')),
          ],
          counter: user(d.str('counted_by')),
        );
    }
  }

  /// The desk's words for it (`cloudRefusalMessage`, DecidedElsewhere).
  static String _decidedBy(
    String? byName,
    DateTime at, {
    required bool approved,
  }) =>
      'Already decided by ${byName ?? 'someone else'} · '
      '${formatDayDateComma(at)} (${approved ? 'approved' : 'rejected'}).';
}
