import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/reports/domain/monthly_summary.dart';
import 'package:lodging_pos/features/reports/domain/occupancy_beds.dart';
import 'package:lodging_pos/features/reports/domain/report_month.dart';
import 'package:lodging_pos/features/reports/domain/report_rows.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';

/// Occupancy & beds (PR 10b, docs/reports.md): every night counted by the
/// rules Today and Money use (`occupancyBetween`, `nightsLetByCategory`,
/// `soldNights`), overstays by the Monthly summary's rule.
void main() {
  DateTime at(int month, int day, [int hour = 0, int minute = 0]) =>
      nairobiInstant(2026, month, day, hour, minute);
  DateTime date(int month, int day) => DateTime.utc(2026, month, day);
  const nov = ReportMonth(2026, 11);
  const dec = ReportMonth(2026, 12);
  // Saturday 5 Dec 2026, 09:30.
  final now = at(12, 5, 9, 30);

  var ids = 0;
  ReportStay stay(
    DateTime checkIn, {
    required String bed,
    int nights = 1,
    String category = 'Deluxe',
    DateTime? checkedOut,
    DateTime? voided,
    int refunded = 0,
  }) {
    final t = toNairobi(checkIn);
    final firstEnd = nairobiInstant(t.year, t.month, t.day + 1, 10);
    return ReportStay(
      id: 's-${ids++}',
      bedId: bed,
      checkInAt: checkIn,
      checkedOutAt: checkedOut ?? addNairobiDays(firstEnd, nights - 1),
      voidedAt: voided,
      refundedNights: refunded,
      charges: [
        ReportCharge(
          kind: ChargeKind.checkIn,
          nights: nights,
          periodStart: checkIn,
          periodEnd: addNairobiDays(firstEnd, nights - 1),
          createdAt: checkIn,
          categoryName: category,
          pricePerNight: 700,
          paymentId: 'p-$ids',
        ),
      ],
    );
  }

  // Four beds: three Deluxe, one VIP.
  const beds = [
    ReportBed(id: 'b-1', roomNumber: '1', label: 'A', categoryName: 'Deluxe'),
    ReportBed(id: 'b-2', roomNumber: '1', label: 'B', categoryName: 'Deluxe'),
    ReportBed(id: 'b-3', roomNumber: '2', label: 'A', categoryName: 'Deluxe'),
    ReportBed(id: 'b-4', roomNumber: '3', label: 'A', categoryName: 'VIP'),
  ];
  ReportRows rows(List<ReportStay> stays, {List<ReportBed> bedList = beds}) =>
      ReportRows(
        moves: const [],
        stays: stays,
        beds: bedList,
        graceMinutes: 60,
      );

  group('occupancy by day: Today’s rule, one day at a time', () {
    final stays = [
      stay(at(12, 1, 19), bed: 'b-1', nights: 3), // 1, 2, 3 Dec
      stay(at(12, 2, 20), bed: 'b-2'), // 2 Dec
      stay(at(12, 4, 21), bed: 'b-4', category: 'VIP'), // 4 Dec
      stay(at(11, 30, 22), bed: 'b-3'), // 30 Nov: November’s
    ];
    final r = occupancyAndBeds(rows(stays), dec, now: now);

    test('one bar per day to today, today marked', () {
      expect(
        [for (final d in r.days) d.date],
        [for (var d = 1; d <= 5; d++) date(12, d)],
      );
      expect([for (final d in r.days) d.nights], [1, 2, 1, 1, 0]);
      expect([for (final d in r.days) d.percent], [25, 50, 25, 25, 0]);
      expect(
        [for (final d in r.days) d.isToday],
        [false, false, false, false, true],
      );
    });

    test('each day equals occupancyBetween for that day', () {
      for (final d in r.days) {
        expect(
          d.percent,
          occupancyBetween(
            [for (final s in stays) s.nights],
            activeBeds: 4,
            first: d.date,
            last: d.date,
          ),
        );
      }
    });

    test('a past month: every day, none marked today', () {
      final past = occupancyAndBeds(rows(stays), nov, now: now);
      expect(past.days, hasLength(30));
      expect(past.days.where((d) => d.isToday), isEmpty);
      expect(past.days.last.nights, 1);
    });
  });

  group('busiest and quietest weekday: the most and fewest nights a day '
      'on average', () {
    test('ties go to the earlier weekday (Monday first)', () {
      // November 2026: 1 Nov is a Sunday. Every Friday night let twice,
      // every Tuesday once.
      final stays = [
        for (final d in [6, 13, 20, 27]) ...[
          stay(at(11, d, 19), bed: 'b-1'),
          stay(at(11, d, 19), bed: 'b-2'),
        ],
        for (final d in [3, 10, 17, 24]) stay(at(11, d, 19), bed: 'b-1'),
      ];
      final r = occupancyAndBeds(rows(stays), nov, now: now);
      expect(r.busiest, DateTime.friday);
      expect(r.quietest, DateTime.monday);
      expect(weekdayName(r.busiest!), 'Friday');
    });

    test('no nights let: neither', () {
      final r = occupancyAndBeds(rows(const []), nov, now: now);
      expect((r.busiest, r.quietest), (null, null));
    });
  });

  test('by category: Money’s nights, over that category’s beds', () {
    final stays = [
      stay(at(11, 2, 19), bed: 'b-1', nights: 30 - 2 + 1), // 2–30 Nov
      stay(at(11, 10, 19), bed: 'b-4', category: 'VIP', nights: 3),
      stay(at(11, 12, 19), bed: 'b-9', category: 'Normal'), // a closed bed
    ];
    final r = occupancyAndBeds(rows(stays), nov, now: now);
    expect(
      [for (final c in r.categories) (c.name, c.nights, c.percent)],
      [('Deluxe', 29, 32), ('VIP', 3, 10), ('Normal', 1, null)],
    );
    final money = nightsLetByCategory(
      [for (final s in stays) s.nights],
      first: date(11, 1),
      last: date(11, 30),
    );
    expect(
      {for (final c in r.categories) c.name: c.nights},
      {for (final c in money) c.name: c.nights},
    );
  });

  test('stays checked in during the month: how many, and their average '
      'nights (refunded nights out, voided stays out)', () {
    final r = occupancyAndBeds(
      rows([
        stay(at(12, 1, 19), bed: 'b-1', nights: 3),
        stay(at(12, 2, 19), bed: 'b-2', nights: 4, refunded: 2),
        stay(at(12, 3, 19), bed: 'b-3', voided: at(12, 3, 20)),
        stay(at(11, 30, 19), bed: 'b-4', nights: 5), // November’s
      ]),
      dec,
      now: now,
    );
    expect(r.stays, 2);
    expect(r.averageNights, 2.5);
    expect(averageNightsLine(r.averageNights), '2.5 nights');
    expect(averageNightsLine(null), '—');
  });

  test('overstays: the summary’s count, their hours in the month, the '
      'longest', () {
    final stays = [
      // Paid until 2 Dec 10:00, out 2 Dec 14:00: 3 hours past grace.
      stay(at(12, 1, 19), bed: 'b-1', checkedOut: at(12, 2, 14)),
      // Paid until 3 Dec 10:00, out 3 Dec 12:30: 1 h 30.
      stay(at(12, 2, 19), bed: 'b-2', checkedOut: at(12, 3, 12, 30)),
      // Out within grace: none.
      stay(at(12, 2, 19), bed: 'b-3', checkedOut: at(12, 3, 10, 30)),
    ];
    final r = occupancyAndBeds(rows(stays), dec, now: now);
    expect(r.overstays, 2);
    expect(r.overstayTotal, const Duration(hours: 4, minutes: 30));
    expect(r.longestOverstay, const Duration(hours: 3));
    expect(r.longestOverstayBed, 'Room 1 · Bed A');
    expect(
      r.overstays,
      monthlySummary(rows(stays), dec, now: now).counts.overstays,
    );
    expect(hoursLine(r.overstayTotal), '4 h 30 min');
    expect(hoursLine(const Duration(hours: 3)), '3 h');
    expect(hoursLine(const Duration(minutes: 20)), '20 min');
  });

  group('beds: the nights each was let, most and least', () {
    final many = [
      for (var i = 1; i <= 12; i++)
        ReportBed(
          id: 'b-$i',
          roomNumber: '${(i + 1) ~/ 2}',
          label: i.isOdd ? 'A' : 'B',
          categoryName: 'Deluxe',
        ),
    ];
    // Bed i let i − 1 nights in November (bed 1 idle).
    final stays = [
      for (var i = 2; i <= 12; i++)
        stay(at(11, 1, 19), bed: 'b-$i', nights: i - 1),
    ];
    final r = occupancyAndBeds(rows(stays, bedList: many), nov, now: now);

    test('the five most let, most first', () {
      expect(
        [for (final b in r.mostLet) (b.bed.id, b.nights)],
        [('b-12', 11), ('b-11', 10), ('b-10', 9), ('b-9', 8), ('b-8', 7)],
      );
    });

    test('the five least let, idle beds first', () {
      expect(
        [for (final b in r.leastLet) (b.bed.id, b.nights)],
        [('b-1', 0), ('b-2', 1), ('b-3', 2), ('b-4', 3), ('b-5', 4)],
      );
      expect(r.leastLet.first.bed.name, 'Room 1 · Bed A');
    });

    test('with ten beds or fewer, each bed shows once', () {
      final few = occupancyAndBeds(rows(stays.take(3).toList()), nov, now: now);
      final shown = [
        for (final b in [...few.mostLet, ...few.leastLet]) b.bed.id,
      ];
      expect(shown.toSet(), hasLength(shown.length));
      expect(shown.toSet(), {'b-1', 'b-2', 'b-3', 'b-4'});
    });
  });
}
