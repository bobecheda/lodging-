import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/reports/domain/cash_staff.dart';
import 'package:lodging_pos/features/reports/domain/report_month.dart';
import 'package:lodging_pos/features/shifts/domain/cash_review.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';

/// Cash & staff (PR 10b, docs/reports.md): built from the same drawer
/// chain and decisions as the Cash page, so every shift's expected,
/// counted, gap and decision equal Cash's.
void main() {
  DateTime at(int month, int day, [int hour = 0, int minute = 0]) =>
      nairobiInstant(2026, month, day, hour, minute);
  const dec = ReportMonth(2026, 12);
  const nov = ReportMonth(2026, 11);
  final now = at(12, 20, 9, 30);

  /// A closed shift: opened at [open], closed 8 hours later.
  ChainShift closed(
    String id,
    String user, {
    required DateTime open,
    int expected = 1000,
    int? first,
    int? counted,
    bool review = false,
  }) => ChainShift(
    id: id,
    userId: user,
    userName: _names[user]!,
    openedAt: open,
    openingFloat: 0,
    closedAt: open.add(const Duration(hours: 8)),
    expectedCash: expected,
    firstCount: first ?? counted ?? expected,
    counted: counted ?? expected,
    needsReview: review,
  );

  ReviewInfo decided(ReviewDecision d) => ReviewInfo(
    decision: d,
    decidedBy: 'Owner Wanjiru',
    decidedAt: at(12, 15),
    reason: d == ReviewDecision.rejected ? 'Count it again' : null,
  );

  CashStaffReport report(
    List<ChainShift> shifts, {
    Map<String, ReviewDecision> decisions = const {},
    List<DrawerStartRecord> starts = const [],
    List<DrawerCountRecord> counts = const [],
    List<StaffVoid> voids = const [],
    List<StaffRefundRequest> refunds = const [],
    ReportMonth month = dec,
  }) => cashAndStaff(
    StaffRows(
      chain: drawerChain(shifts: shifts, starts: starts, counts: counts),
      decisions: {
        for (final MapEntry(:key, :value) in decisions.entries)
          'shift:$key': decided(value),
      },
      voids: voids,
      refundRequests: refunds,
      names: _names,
    ),
    month,
    now: now,
  );

  group('a shift belongs to the month it was opened', () {
    test('opened 30 Nov 22:00, closed 1 Dec: November’s', () {
      final shifts = [closed('s-1', 'u-amina', open: at(11, 30, 22))];
      expect(report(shifts, month: nov).people.single.shifts, hasLength(1));
      expect(report(shifts).people, isEmpty);
    });

    test('the current month stops at now', () {
      final shifts = [closed('s-1', 'u-amina', open: at(12, 21, 6))];
      expect(report(shifts).people, isEmpty);
    });
  });

  group('per person: closes, reviews, short and over', () {
    final shifts = [
      // Matched first time.
      closed('s-1', 'u-amina', open: at(12, 1, 6)),
      // Matched on recount.
      closed('s-2', 'u-amina', open: at(12, 2, 6), first: 900, counted: 1000),
      // Short 300, approved.
      closed('s-3', 'u-amina', open: at(12, 3, 6), counted: 700, review: true),
      // Over 200, rejected.
      closed('s-4', 'u-amina', open: at(12, 4, 6), counted: 1200, review: true),
      // Short 100, waiting.
      closed('s-5', 'u-amina', open: at(12, 5, 6), counted: 900, review: true),
      // Still open.
      ChainShift(
        id: 's-6',
        userId: 'u-amina',
        userName: 'Amina Otieno',
        openedAt: at(12, 20, 6),
        openingFloat: 0,
      ),
    ];
    final amina = report(
      shifts,
      decisions: {
        's-3': ReviewDecision.approved,
        's-4': ReviewDecision.rejected,
      },
    ).people.single;

    test('the counts', () {
      expect(amina.name, 'Amina Otieno');
      expect(amina.shifts, hasLength(6));
      expect(amina.matchedFirstTime, 1);
      expect(amina.matchedOnRecount, 1);
      expect((amina.approved, amina.rejected, amina.waiting), (1, 1, 1));
      expect(amina.neededReview, 3);
      expect(amina.short, 400);
      expect(amina.over, 200);
    });

    test('each shift: date, expected, counted, result, oldest first', () {
      expect(
        [for (final s in amina.shifts) s.resultLine],
        [
          'Exact',
          'Exact · on recount',
          'Short KES 300 · approved',
          'Over KES 200 · rejected',
          'Short KES 100 · waiting for review',
          'Still open',
        ],
      );
      expect(
        amina.summaryLine,
        '6 shifts · 3 needed review · short KES 400 · over KES 200',
      );
      expect(
        StaffPerson(
          id: 'u',
          name: 'U',
          shifts: [amina.shifts.first],
        ).summaryLine,
        '1 shift',
      );
      expect(amina.reviewsLine, '1 approved · 1 rejected · 1 waiting');
      final s3 = amina.shifts[2];
      expect((s3.openedAt, s3.expected, s3.counted), (at(12, 3, 6), 1000, 700));
      expect(amina.shifts.last.expected, isNull);
    });
  });

  group('voids by the void’s date; refunds by when they were requested', () {
    final shifts = [
      closed('s-1', 'u-amina', open: at(12, 1, 6)),
      closed('s-2', 'u-john', open: at(12, 2, 6)),
    ];
    final r = report(
      shifts,
      voids: [
        (by: 'u-john', at: at(12, 3, 9)),
        (by: 'u-john', at: at(11, 30, 9)), // November's
        (by: 'u-john', at: at(11, 30, 10)), // November's, again
      ],
      refunds: [
        (by: 'u-amina', at: at(12, 4, 8), amount: 1400),
        (by: 'u-amina', at: at(12, 6, 8), amount: 700),
        (by: 'u-amina', at: at(11, 29, 8), amount: 500), // November's
      ],
    );
    StaffPerson who(String id) => r.people.firstWhere((p) => p.id == id);

    test('counted for the people who worked a shift', () {
      expect([for (final p in r.people) p.id]..sort(), ['u-amina', 'u-john']);
      expect(who('u-john').voids, 1);
      expect(who('u-amina').voids, 0);
      expect(who('u-amina').refundsRequested, 2);
      expect(who('u-amina').refundsRequestedAmount, 2100);
    });
  });

  group('people with no shift in the month who voided something or asked '
      'for a refund are listed too', () {
    final r = report(
      [closed('s-1', 'u-amina', open: at(12, 1, 6))],
      voids: [
        (by: 'u-owner', at: at(12, 3, 9)), // void only
        (by: 'u-owner', at: at(12, 8, 9)),
        (by: 'u-mary', at: at(12, 5, 9)), // both
        (by: 'u-peter', at: at(11, 30, 9)), // November's: not listed
      ],
      refunds: [
        (by: 'u-grace', at: at(12, 4, 8), amount: 1400), // refund only
        (by: 'u-mary', at: at(12, 6, 8), amount: 700),
      ],
    );
    StaffPerson who(String id) => r.people.firstWhere((p) => p.id == id);

    test('void only: their voids, no shifts', () {
      final owner = who('u-owner');
      expect(owner.name, 'Owner Wanjiru');
      expect(owner.shifts, isEmpty);
      expect(owner.voids, 2);
      expect(owner.refundsRequested, 0);
      expect(owner.summaryLine, 'No shifts · 2 voids');
      expect(owner.flagged, isTrue, reason: 'voids with no shift: red text');
    });

    test('refund only: their requests, no shifts', () {
      final grace = who('u-grace');
      expect(grace.shifts, isEmpty);
      expect(grace.voids, 0);
      expect((grace.refundsRequested, grace.refundsRequestedAmount), (1, 1400));
      expect(grace.summaryLine, 'No shifts · 1 refund requested');
      expect(grace.flagged, isFalse);
    });

    test('both: voids and requests', () {
      final mary = who('u-mary');
      expect(mary.shifts, isEmpty);
      expect(mary.voids, 1);
      expect((mary.refundsRequested, mary.refundsRequestedAmount), (1, 700));
      expect(mary.summaryLine, 'No shifts · 1 void · 1 refund requested');
      expect(mary.flagged, isTrue);
    });

    test('nothing in the month: not listed', () {
      expect(r.people.map((p) => p.id), isNot(contains('u-peter')));
    });

    test('sorted by the same rule: most problems first, then the short '
        'and over, then the name', () {
      final sorted = report(
        [
          closed('s-1', 'u-amina', open: at(12, 1, 6)),
          closed('s-2', 'u-john', open: at(12, 2, 6), counted: 900),
          closed('s-3', 'u-peter', open: at(12, 3, 6), first: 9),
        ],
        voids: [
          (by: 'u-owner', at: at(12, 3, 9)),
          (by: 'u-grace', at: at(12, 3, 9)),
        ],
      );
      expect(
        [for (final p in sorted.people) p.id],
        ['u-peter', 'u-john', 'u-amina', 'u-grace', 'u-owner'],
      );
    });

    test('a person the names don’t know is "Unknown user"', () {
      final r = cashAndStaff(
        StaffRows(
          chain: const [],
          decisions: const {},
          voids: [(by: 'u-gone', at: at(12, 3, 9))],
        ),
        dec,
        now: now,
      );
      expect(r.people.single.name, 'Unknown user');
    });
  });

  test('most problems first: reviews and recounts, then the short and '
      'over, then the name', () {
    final r = report([
      closed('s-1', 'u-amina', open: at(12, 1, 6)),
      closed('s-2', 'u-john', open: at(12, 2, 6), counted: 900),
      closed('s-3', 'u-grace', open: at(12, 3, 6), counted: 500, review: true),
      closed('s-4', 'u-mary', open: at(12, 4, 6), first: 9, counted: 1000),
      closed('s-5', 'u-peter', open: at(12, 5, 6), counted: 950),
    ]);
    expect(
      [for (final p in r.people) p.id],
      ['u-grace', 'u-mary', 'u-john', 'u-peter', 'u-amina'],
    );
    expect(r.people.first.problems, 1);
  });

  group('the drawer: checks, collections, the starting cash', () {
    DrawerCountRecord count(
      String id,
      DrawerCountKind kind,
      DateTime when, {
      int expected = 2000,
      int counted = 2000,
      int removed = 0,
      bool review = false,
    }) => DrawerCountRecord(
      id: id,
      kind: kind,
      at: when,
      expected: expected,
      firstCount: counted,
      counted: counted,
      by: 'Grace Mwangi',
      present: 'Amina Otieno',
      removed: removed,
      needsReview: review,
    );

    final r = report(
      const [],
      starts: [
        DrawerStartRecord(
          id: 'd-0',
          at: at(12, 1, 5),
          counted: 3000,
          by: 'Grace Mwangi',
        ),
      ],
      counts: [
        count('d-1', DrawerCountKind.check, at(12, 3, 12)),
        count(
          'd-2',
          DrawerCountKind.check,
          at(12, 5, 12),
          counted: 1800,
          review: true,
        ),
        count('d-3', DrawerCountKind.check, at(11, 28, 12)), // November's
        count(
          'd-4',
          DrawerCountKind.collect,
          at(12, 7, 18),
          counted: 5000,
          expected: 5000,
          removed: 4000,
        ),
      ],
    );

    test('checks: how many, and how many matched', () {
      expect((r.drawer.checks, r.drawer.checksMatched), (2, 1));
    });

    test('collections: when, taken, left', () {
      expect(r.drawer.collections, [
        (at: at(12, 7, 18), taken: 4000, left: 1000),
      ]);
    });

    test('the starting cash, when counted in the month', () {
      expect(r.drawer.start, (at: at(12, 1, 5), counted: 3000));
      expect(report(const [], month: nov).drawer.start, isNull);
    });
  });
}

const _names = {
  'u-amina': 'Amina Otieno',
  'u-john': 'John Kamau',
  'u-grace': 'Grace Mwangi',
  'u-mary': 'Mary Njeri',
  'u-peter': 'Peter Ouma',
  'u-owner': 'Owner Wanjiru',
};
