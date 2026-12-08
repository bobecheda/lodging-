import '../../../core/auth/user_account.dart';
import '../../../core/settings/setting_defaults.dart';
import '../../dashboard/domain/dashboard.dart';
import '../../payments/domain/payment_rules.dart';
import '../../reports/domain/cash_staff.dart';
import '../../reports/domain/report_month.dart';
import '../../reports/domain/report_rows.dart';
import '../../setup/domain/prices_settings.dart';
import '../../stays/domain/stay_rules.dart';
import 'owner_cash_repository.dart';
import 'owner_cloud.dart';
import 'owner_rows.dart';

/// The owner's reports on the phone (PR 10): the rows one month needs, and
/// the span it is compared with, read from the cloud column by column
/// (never a guest's details). The figures are worked out by the shared
/// rules in `features/reports/domain`; `parity_test.dart` checks them
/// against the desk's own rows.
class OwnerReportsRepository {
  OwnerReportsRepository(this._cloud, this._cash);

  final OwnerCloud _cloud;

  /// Cash & staff is built from Cash's own chain and decisions.
  final OwnerCashRepository _cash;

  /// When the first payment was received: the month picker starts there.
  Future<DateTime?> firstPaymentAt() async {
    final first = await _cloud.rows(
      'payments',
      ['received_at'],
      orderBy: 'received_at',
      limit: 1,
    );
    return first.firstOrNull?.time('received_at');
  }

  /// What [month]'s reports need at [now] (the server's time).
  Future<ReportRows> load(ReportMonth month, DateTime now) async {
    final from = ReportComparison.of(month, now).from.toIso8601String();
    final to = month.end.toIso8601String();
    final voidedAt = {
      for (final v in await _cloud.rows('voids', [
        'target_type',
        'target_id',
        'voided_at',
      ]))
        (v.str('target_type'), v.str('target_id')): v.time('voided_at'),
    };

    final moves = [
      for (final p in await _cloud.rows(
        'payments',
        ['id', 'received_at', 'amount', 'method'],
        where: [Gte('received_at', from), Lt('received_at', to)],
      ))
        MoneyMove(
          at: p.time('received_at'),
          amount: p.integer('amount'),
          method: PaymentMethod.parse(p.str('method')),
          isPayout: false,
          voided: voidedAt.containsKey(('payment', p.str('id'))),
        ),
      for (final r in await _cloud.rows(
        'refunds',
        ['id', 'paid_at', 'amount', 'method'],
        where: [Gte('paid_at', from), Lt('paid_at', to)],
      ))
        MoneyMove(
          at: r.time('paid_at'),
          amount: r.integer('amount'),
          method: PaymentMethod.parse(r.str('method')),
          isPayout: true,
          voided: voidedAt.containsKey(('refund', r.str('id'))),
        ),
    ];

    // The stays with a night, a check-in or an overstay in the span: a
    // charge ending in it, still in a bed, or out during it.
    final stayIds = {
      for (final c in await _cloud.rows(
        'stay_charges',
        ['stay_id'],
        where: [Gte('period_end', from), Lt('period_start', to)],
      ))
        c.str('stay_id'),
      for (final s in await _cloud.rows(
        'stays',
        ['id'],
        where: const [Eq('status', 'active')],
      ))
        s.str('id'),
      for (final s in await _cloud.rows(
        'stays',
        ['id'],
        where: [Gte('checked_out_at', from), Lt('checked_out_at', to)],
      ))
        s.str('id'),
    }.toList();

    return ReportRows(
      moves: moves,
      stays: stayIds.isEmpty
          ? const []
          : await _stays(stayIds, voidedAt, before: month.end),
      beds: await _activeBeds(),
      graceMinutes: await _graceMinutes(),
    );
  }

  /// [ids]' stays with every charge (an overstay needs the paid-until it
  /// started from) and the nights a refund took back; those checked in
  /// before [before] only.
  Future<List<ReportStay>> _stays(
    List<String> ids,
    Map<(String, String), DateTime> voidedAt, {
    required DateTime before,
  }) async {
    final charges = <String, List<ReportCharge>>{};
    for (final c in await _cloud.rows(
      'stay_charges',
      [
        'stay_id',
        'payment_id',
        'kind',
        'nights',
        'period_start',
        'period_end',
        'created_at',
        'category_name',
        'price_per_night',
      ],
      where: [InList('stay_id', ids)],
    )) {
      (charges[c.str('stay_id')] ??= []).add(
        ReportCharge(
          kind: ChargeKind.parse(c.str('kind')),
          nights: c.integer('nights'),
          periodStart: c.time('period_start'),
          periodEnd: c.time('period_end'),
          createdAt: c.time('created_at'),
          categoryName: c.str('category_name'),
          pricePerNight: c.integer('price_per_night'),
          paymentId: c.str('payment_id'),
        ),
      );
    }
    final refunds = await _cloud.rows(
      'refunds',
      ['id', 'stay_id', 'nights'],
      where: [InList('stay_id', ids)],
    );
    final rejected = refunds.isEmpty
        ? const <String>{}
        : {
            for (final d in await _cloud.rows(
              'refund_decisions',
              ['refund_id'],
              where: [
                const Eq('decision', 'rejected'),
                InList('refund_id', [for (final r in refunds) r.str('id')]),
              ],
            ))
              d.str('refund_id'),
          };
    final refunded = {
      for (final r in refunds)
        if (!rejected.contains(r.str('id')))
          r.str('stay_id'): r.integer('nights'),
    };
    return [
      for (final s in await _cloud.rows(
        'stays',
        ['id', 'bed_id', 'check_in_at', 'checked_out_at'],
        where: [InList('id', ids), Lt('check_in_at', before.toIso8601String())],
      ))
        ReportStay(
          id: s.str('id'),
          bedId: s.str('bed_id'),
          checkInAt: s.time('check_in_at'),
          checkedOutAt: s.timeOrNull('checked_out_at'),
          voidedAt: voidedAt[('stay', s.str('id'))],
          refundedNights: refunded[s.str('id')] ?? 0,
          charges: charges[s.str('id')] ?? const [],
        ),
    ];
  }

  /// Active beds in open rooms, as the bed board (and Today) counts them,
  /// with their room, label and category.
  Future<List<ReportBed>> _activeBeds() async {
    final rooms = {
      for (final r in await _cloud.rows(
        'rooms',
        ['id', 'room_number'],
        where: const [Eq('is_active', true)],
      ))
        r.str('id'): r.str('room_number'),
    };
    final categories = {
      for (final c in await _cloud.rows('bed_categories', ['id', 'name']))
        c.str('id'): c.str('name'),
    };
    return [
      for (final b in await _cloud.rows(
        'beds',
        ['id', 'room_id', 'label', 'category_id'],
        where: const [Eq('is_active', true)],
      ))
        if (rooms[b.str('room_id')] case final room?)
          ReportBed(
            id: b.str('id'),
            roomNumber: room,
            label: b.str('label'),
            categoryName: categories[b.str('category_id')] ?? '',
          ),
    ];
  }

  /// Cash & staff's rows for [month] at [now]: Cash's chain and decisions
  /// (as [owner] sees them), and the month's voids and refund requests
  /// (who and when; refunds' amounts, never their payout phone), and
  /// everyone's name for those who opened no shift.
  Future<StaffRows> staff(
    UserAccount owner,
    ReportMonth month,
    DateTime now,
  ) async {
    final page = (await _cash.load(owner, now)).page;
    final from = month.start.toIso8601String();
    final to = month.end.toIso8601String();
    final users = await loadUsers(_cloud);
    return StaffRows(
      chain: page.chain,
      decisions: page.decisions,
      names: {
        for (final MapEntry(:key, :value) in users.entries) key: value.name,
      },
      voids: [
        for (final v in await _cloud.rows(
          'voids',
          ['voided_by', 'voided_at'],
          where: [Gte('voided_at', from), Lt('voided_at', to)],
        ))
          (by: v.str('voided_by'), at: v.time('voided_at')),
      ],
      refundRequests: [
        for (final r in await _cloud.rows(
          'refunds',
          ['requested_by', 'requested_at', 'amount'],
          where: [Gte('requested_at', from), Lt('requested_at', to)],
        ))
          (
            by: r.str('requested_by'),
            at: r.time('requested_at'),
            amount: r.integer('amount'),
          ),
      ],
    );
  }

  Future<int> _graceMinutes() async {
    final rows = await _cloud.rows(
      'settings',
      ['value'],
      where: const [Eq('key', SettingKeys.graceMinutes)],
    );
    return graceMinutesFrom(rows.firstOrNull?.strOrNull('value'));
  }
}
