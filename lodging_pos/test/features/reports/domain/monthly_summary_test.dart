import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/reports/domain/monthly_summary.dart';
import 'package:lodging_pos/features/reports/domain/overstay.dart';
import 'package:lodging_pos/features/reports/domain/report_month.dart';
import 'package:lodging_pos/features/reports/domain/report_rows.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';

/// The Monthly summary's rules (PR 10a), one group per definition in
/// docs/reports.md.
void main() {
  DateTime at(int month, int day, [int hour = 0, int minute = 0]) =>
      nairobiInstant(2026, month, day, hour, minute);

  MoneyMove paid(
    DateTime when,
    int amount, {
    PaymentMethod method = PaymentMethod.cash,
    bool payout = false,
    bool voided = false,
  }) => MoneyMove(
    at: when,
    amount: amount,
    method: method,
    isPayout: payout,
    voided: voided,
  );

  var ids = 0;

  /// A stay checked in at [checkIn] for [nights] nights (first checkout
  /// 10:00 the next day), then [more] charges.
  ReportStay stay(
    DateTime checkIn, {
    int nights = 1,
    int price = 700,
    String category = 'Deluxe',
    String? payment,
    List<ReportCharge> more = const [],
    DateTime? checkedOut,
    DateTime? voided,
    int refunded = 0,
    String bed = 'b-1',
  }) {
    final t = toNairobi(checkIn);
    final firstEnd = nairobiInstant(t.year, t.month, t.day + 1, 10);
    final end = addNairobiDays(firstEnd, nights - 1);
    return ReportStay(
      id: 's-${ids++}',
      bedId: bed,
      checkInAt: checkIn,
      checkedOutAt: checkedOut,
      voidedAt: voided,
      refundedNights: refunded,
      charges: [
        ReportCharge(
          kind: ChargeKind.checkIn,
          nights: nights,
          periodStart: checkIn,
          periodEnd: end,
          createdAt: checkIn,
          categoryName: category,
          pricePerNight: price,
          paymentId: payment ?? 'p-$ids',
        ),
        ...more,
      ],
    );
  }

  ReportCharge later(
    ChargeKind kind, {
    required DateTime from,
    required int nights,
    required DateTime recorded,
  }) => ReportCharge(
    kind: kind,
    nights: nights,
    periodStart: from,
    periodEnd: addNairobiDays(from, nights),
    createdAt: recorded,
    categoryName: 'Deluxe',
    pricePerNight: 700,
    paymentId: 'p-late-${ids++}',
  );

  ReportRows rows({
    List<MoneyMove> moves = const [],
    List<ReportStay> stays = const [],
    int beds = 10,
  }) => ReportRows(
    moves: moves,
    stays: stays,
    beds: [
      for (var i = 0; i < beds; i++)
        ReportBed(
          id: 'b-$i',
          roomNumber: '${i ~/ 2 + 1}',
          label: i.isEven ? 'A' : 'B',
          categoryName: 'Deluxe',
        ),
    ],
    graceMinutes: 60,
  );

  group('months are Nairobi months; the current one is "to date"', () {
    final now = at(12, 5, 9, 30);

    test('labels, the month before, and where the money stops', () {
      final dec = ReportMonth.of(now);
      expect(dec.label(now), 'December 2026 (to date)');
      expect(dec.until(now), now);
      expect(dec.previous.label(now), 'November 2026');
      expect(dec.previous.until(now), dec.start);
      expect(const ReportMonth(2026, 1).previous, const ReportMonth(2025, 12));
      expect(dec.code, '2026-12');
    });

    test('a moment late on 31 Oct UTC can already be 1 Nov in Nairobi', () {
      final utc = DateTime.utc(2026, 10, 31, 22); // 01:00 on 1 Nov, Nairobi
      expect(ReportMonth.of(utc), const ReportMonth(2026, 11));
    });

    test('the months to pick: this one back to the first payment', () {
      expect(reportMonths(firstData: at(9, 29, 19), now: now), const [
        ReportMonth(2026, 12),
        ReportMonth(2026, 11),
        ReportMonth(2026, 10),
        ReportMonth(2026, 9),
      ]);
      expect(reportMonths(firstData: null, now: now), [ReportMonth.of(now)]);
    });

    test('the nights counted: the 1st to tonight while current, else all', () {
      final dec = ReportMonth.of(now);
      expect(dec.dates(now), (
        first: DateTime.utc(2026, 12, 1),
        last: DateTime.utc(2026, 12, 5),
      ));
      expect(dec.previous.dates(now), (
        first: DateTime.utc(2026, 11, 1),
        last: DateTime.utc(2026, 11, 30),
      ));
    });
  });

  group('a night belongs to the date it starts', () {
    test('the night of 30 Nov (out 1 Dec 10:00) is November’s', () {
      final now = at(12, 5, 9, 30);
      final s = stay(at(11, 30, 19));
      final r = rows(stays: [s]);
      expect(
        monthlySummary(r, const ReportMonth(2026, 11), now: now).bedNightsLet,
        1,
      );
      expect(monthlySummary(r, ReportMonth.of(now), now: now).bedNightsLet, 0);
    });
  });

  group('5. comparisons', () {
    test('the current month against last month to the same moment', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        moves: [
          paid(at(11, 3), 1000), // before 5 Nov 09:30: compared
          paid(at(11, 20), 5000), // after: not
          paid(at(12, 2), 1100),
        ],
      );
      final s = monthlySummary(r, ReportMonth.of(now), now: now);
      expect(s.net, 1100);
      expect(s.netBefore, 1000);
      expect(s.netLine, '▲ 10% vs November');
    });

    test('a past month against the whole month before it', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        moves: [
          paid(at(10, 3), 1000),
          paid(at(10, 30), 1000),
          paid(at(11, 2), 1500),
        ],
      );
      final s = monthlySummary(r, const ReportMonth(2026, 11), now: now);
      expect(s.netBefore, 2000);
      expect(s.netLine, '▼ 25% vs October');
    });

    test('nothing the month before: no arrow', () {
      final now = at(12, 5, 9, 30);
      final s = monthlySummary(
        rows(moves: [paid(at(12, 2), 1100)]),
        ReportMonth.of(now),
        now: now,
      );
      expect(s.netLine, 'Nothing taken in November to compare');
    });
  });

  group('money: the same rule as Money (moneyIn)', () {
    test('net, received, refunds paid, cash against M-Pesa', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        moves: [
          paid(at(12, 1, 8), 3000),
          paid(at(12, 2, 8), 1000, method: PaymentMethod.paybill),
          paid(at(12, 3, 12), 700, payout: true),
        ],
      );
      final s = monthlySummary(r, ReportMonth.of(now), now: now);
      final money = periodMoney(r.moves, MoneyPeriod.month, now);
      expect(
        (s.net, s.money.received, s.money.refundsPaid, s.netBefore),
        (money.net, money.received, money.refundsPaid, money.before),
      );
      expect(
        (s.net, s.money.takings.cash, s.money.takings.mpesa),
        (3300, 2300, 1000),
      );
      expect((s.cashPercent, s.mpesaPercent), (70, 30));
      expect((s.counts.refunds, s.counts.refundsAmount), (1, 700));
    });
  });

  group('3. voids: the summary counts them by the money’s own date', () {
    test('a November payment voided in December is November’s', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        moves: [
          paid(at(11, 30, 19), 700, voided: true),
          paid(at(12, 1, 8), 3000),
        ],
      );
      final nov = monthlySummary(r, const ReportMonth(2026, 11), now: now);
      final dec = monthlySummary(r, ReportMonth.of(now), now: now);
      expect((nov.counts.voids, nov.counts.voidsAmount), (1, 700));
      expect((dec.counts.voids, dec.counts.voidsAmount), (0, 0));
      expect(nov.net, 0);
      expect(nov.money.voided, 700);
    });
  });

  group('4. check-ins are events; beds let are counted apart', () {
    test('a whole room let at once is one check-in, two beds let', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        stays: [
          stay(at(12, 1, 19), payment: 'p-room', bed: 'b-1'),
          stay(at(12, 1, 19), payment: 'p-room', bed: 'b-2'),
          stay(at(12, 2, 19), bed: 'b-3'),
        ],
      );
      final s = monthlySummary(r, ReportMonth.of(now), now: now);
      expect((s.counts.checkIns, s.counts.bedsLet), (2, 3));
    });

    test('a voided stay is left out; a check-in at 23:30 on 30 Nov is '
        'November’s', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        stays: [
          stay(at(12, 2, 19), voided: at(12, 2, 19, 5)),
          stay(at(11, 30, 23, 30)),
        ],
      );
      final dec = monthlySummary(r, ReportMonth.of(now), now: now);
      final nov = monthlySummary(r, const ReportMonth(2026, 11), now: now);
      expect((dec.counts.checkIns, dec.counts.bedsLet), (0, 0));
      expect((nov.counts.checkIns, nov.counts.bedsLet), (1, 1));
    });

    test('extensions: by when they were recorded; voided stays left out', () {
      final now = at(12, 5, 9, 30);
      final r = rows(
        stays: [
          stay(
            at(11, 29, 19),
            nights: 2, // paid until 1 Dec 10:00
            more: [
              later(
                ChargeKind.extension,
                from: at(12, 1, 10),
                nights: 2,
                recorded: at(11, 30, 20), // recorded in November
              ),
              later(
                ChargeKind.extension,
                from: at(12, 3, 10),
                nights: 1,
                recorded: at(12, 2, 9),
              ),
            ],
          ),
          stay(
            at(12, 1, 19),
            voided: at(12, 3, 9),
            more: [
              later(
                ChargeKind.extension,
                from: at(12, 2, 10),
                nights: 1,
                recorded: at(12, 2, 8),
              ),
            ],
          ),
        ],
      );
      expect(
        monthlySummary(r, ReportMonth.of(now), now: now).counts.extensions,
        1,
      );
      expect(
        monthlySummary(
          r,
          const ReportMonth(2026, 11),
          now: now,
        ).counts.extensions,
        1,
      );
    });
  });

  group('1. overstay: past paid-until + grace, until covered, out, voided '
      'or now', () {
    // Paid until Wed 2 Dec 10:00; grace 60 min, so overstaying from 11:00.
    final checkIn = at(12, 1, 19);
    final paidUntil = at(12, 2, 10);
    const grace = 60;

    test('checked out within the grace period: none', () {
      final s = stay(checkIn, checkedOut: at(12, 2, 10, 50));
      expect(overstaysOf(s, graceMinutes: grace, now: at(12, 5)), isEmpty);
    });

    test('a late checkout at 11:30: 30 minutes, ended by its charge', () {
      final s = stay(
        checkIn,
        checkedOut: at(12, 2, 11, 30),
        more: [
          later(
            ChargeKind.lateCheckout,
            from: paidUntil,
            nights: 1,
            recorded: at(12, 2, 11, 30),
          ),
        ],
      );
      expect(overstaysOf(s, graceMinutes: grace, now: at(12, 5)), [
        (from: at(12, 2, 11), to: at(12, 2, 11, 30)),
      ]);
    });

    test('extended within the grace period: none; at 14:00: three hours', () {
      final inGrace = stay(
        checkIn,
        more: [
          later(
            ChargeKind.extension,
            from: paidUntil,
            nights: 1,
            recorded: at(12, 2, 10, 45),
          ),
        ],
      );
      expect(
        overstaysOf(inGrace, graceMinutes: grace, now: at(12, 3, 9)),
        isEmpty,
      );
      final late = stay(
        checkIn,
        more: [
          later(
            ChargeKind.extension,
            from: paidUntil,
            nights: 1,
            recorded: at(12, 2, 14),
          ),
        ],
      );
      expect(overstaysOf(late, graceMinutes: grace, now: at(12, 3, 9)), [
        (from: at(12, 2, 11), to: at(12, 2, 14)),
      ]);
    });

    test('a void ends it', () {
      final s = stay(checkIn, voided: at(12, 2, 13));
      expect(overstaysOf(s, graceMinutes: grace, now: at(12, 5)), [
        (from: at(12, 2, 11), to: at(12, 2, 13)),
      ]);
    });

    test('still in the bed: it runs to now', () {
      final s = stay(checkIn);
      expect(overstaysOf(s, graceMinutes: grace, now: at(12, 2, 16)), [
        (from: at(12, 2, 11), to: at(12, 2, 16)),
      ]);
    });

    test('across two months, each month counts only its own hours', () {
      // Paid until Mon 30 Nov 10:00, out 1 Dec 11:00 with a late charge.
      final s = stay(
        at(11, 29, 19),
        checkedOut: at(12, 1, 11),
        more: [
          later(
            ChargeKind.lateCheckout,
            from: at(11, 30, 10),
            nights: 1,
            recorded: at(12, 1, 11),
          ),
        ],
      );
      final spans = overstaysOf(s, graceMinutes: grace, now: at(12, 5));
      const nov = ReportMonth(2026, 11);
      const dec = ReportMonth(2026, 12);
      expect(
        overstayWithin(spans, from: nov.start, to: nov.end),
        const Duration(hours: 13),
      );
      expect(
        overstayWithin(spans, from: dec.start, to: dec.end),
        const Duration(hours: 11),
      );
      final r = rows(stays: [s]);
      final now = at(12, 5, 9, 30);
      expect(monthlySummary(r, nov, now: now).counts.overstays, 1);
      expect(monthlySummary(r, dec, now: now).counts.overstays, 1);
      expect(
        monthlySummary(
          r,
          const ReportMonth(2026, 10),
          now: now,
        ).counts.overstays,
        0,
      );
    });
  });

  group('2. bed-nights available: today’s active beds × the days', () {
    test('a past month: beds × its days; to date: beds × days so far', () {
      final now = at(12, 5, 9, 30);
      final r = rows(beds: 4, stays: [stay(at(12, 1, 19), nights: 2)]);
      final dec = monthlySummary(r, ReportMonth.of(now), now: now);
      final nov = monthlySummary(r, const ReportMonth(2026, 11), now: now);
      expect((dec.bedNightsLet, dec.bedNightsAvailable), (2, 20));
      expect(dec.occupancy, 10);
      expect(nov.bedNightsAvailable, 120);
    });

    test('the same function as Today’s This month card', () {
      final now = at(12, 5, 9, 30);
      final stays = [
        stay(at(11, 2, 19), nights: 3),
        stay(at(12, 1, 19), nights: 2),
      ];
      final r = rows(beds: 4, stays: stays);
      final s = monthlySummary(r, ReportMonth.of(now), now: now);
      final today = thisMonth(
        moves: const [],
        stays: [for (final x in stays) x.nights],
        activeBeds: 4,
        now: now,
      );
      expect(
        (s.occupancy, s.occupancyBefore),
        (today.occupancy, today.occupancyLastMonth),
      );
      // 2 of 20 bed-nights against 3 of 20 by 5 Nov.
      expect(s.occupancyLine, '▼ 5 pts vs November');
    });
  });

  group('by category: nights let, value, average a night', () {
    test('as Money’s By category, plus the average', () {
      final now = at(12, 5, 9, 30);
      final stays = [
        stay(at(12, 1, 19), nights: 2, price: 700),
        stay(at(12, 2, 19), price: 650),
        stay(at(12, 1, 19), category: 'Comfort', price: 600),
      ];
      final s = monthlySummary(
        rows(stays: stays),
        ReportMonth.of(now),
        now: now,
      );
      final dates = periodDates(MoneyPeriod.month, now);
      final money = nightsLetByCategory(
        [for (final x in stays) x.nights],
        first: dates.first,
        last: dates.last,
      );
      expect(
        [for (final c in s.categories) (c.name, c.nights, c.value)],
        [for (final c in money) (c.name, c.nights, c.value)],
      );
      final deluxe = s.categories.first;
      expect((deluxe.name, deluxe.nights, deluxe.value), ('Deluxe', 3, 2050));
      expect(deluxe.averagePrice, 683);
    });
  });
}
