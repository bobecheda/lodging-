/// The owner's Monthly summary (PR 10a, brief "Owner reports (PR 10)",
/// docs/reports.md). Every figure that Money, Today or Cash also shows is
/// worked out by the same function they use (`moneyIn`,
/// `occupancyBetween`, `nightsLetByCategory`), so the two always agree.
/// Pure Dart.
library;

import '../../dashboard/domain/dashboard.dart';
import '../../stays/domain/stay_rules.dart';
import 'overstay.dart';
import 'report_month.dart';
import 'report_rows.dart';

/// One category's nights let in the month.
final class CategoryReport {
  const CategoryReport({
    required this.name,
    required this.nights,
    required this.value,
  });

  final String name;
  final int nights;

  /// Whole KES, at each stay's locked price.
  final int value;

  /// Whole KES a night, rounded.
  int get averagePrice => nights == 0 ? 0 : (value / nights).round();
}

/// The month's counts (docs/reports.md).
final class ReportCounts {
  const ReportCounts({
    required this.checkIns,
    required this.bedsLet,
    required this.extensions,
    required this.refunds,
    required this.refundsAmount,
    required this.voids,
    required this.voidsAmount,
    required this.overstays,
  });

  /// Check-in events: beds let together (one payment) count once.
  final int checkIns;

  /// Beds let at those check-ins (one stay each).
  final int bedsLet;
  final int extensions;

  /// Refunds paid, and their total.
  final int refunds;
  final int refundsAmount;

  /// Payments voided (by the payment's date), and their total.
  final int voids;
  final int voidsAmount;

  /// Stays that overstayed during the month.
  final int overstays;
}

final class MonthlySummary {
  const MonthlySummary({
    required this.month,
    required this.compared,
    required this.money,
    required this.netBefore,
    required this.bedNightsLet,
    required this.bedNightsAvailable,
    required this.occupancy,
    required this.occupancyBefore,
    required this.categories,
    required this.counts,
  });

  final ReportMonth month;
  final ReportComparison compared;
  final MoneyIn money;

  /// Net over the compared span.
  final int netBefore;
  final int bedNightsLet;
  final int bedNightsAvailable;
  final int? occupancy;
  final int? occupancyBefore;

  /// Most valuable first.
  final List<CategoryReport> categories;
  final ReportCounts counts;

  int get net => money.net;

  /// Whole percent of the net taken in cash; null with no net to share.
  int? get cashPercent => net <= 0
      ? null
      : (money.takings.cash * 100 / net).round().clamp(0, 100).toInt();

  int? get mpesaPercent => switch (cashPercent) {
    final cash? => 100 - cash,
    null => null,
  };

  String get _vs => monthName(compared.month.start);

  /// "▲ 8% vs November".
  String get netLine => percentChangeLine(
    net,
    netBefore,
    vs: _vs,
    empty: 'Nothing taken in $_vs to compare',
  );

  /// "▼ 3 pts vs November".
  String get occupancyLine => pointsChangeLine(
    occupancy,
    occupancyBefore,
    vs: _vs,
    empty: 'No beds to compare',
  );
}

/// [month]'s summary from [rows], at [now] (the server's time).
MonthlySummary monthlySummary(
  ReportRows rows,
  ReportMonth month, {
  required DateTime now,
}) {
  final until = month.until(now);
  final compared = ReportComparison.of(month, now);
  final dates = month.dates(now);
  final nights = [for (final s in rows.stays) s.nights];

  final checkIns = [
    for (final s in rows.stays)
      if (!s.voided &&
          !s.checkInAt.isBefore(month.start) &&
          s.checkInAt.isBefore(until))
        s,
  ];
  bool inMonth(DateTime at) => !at.isBefore(month.start) && at.isBefore(until);
  final money = moneyIn(rows.moves, from: month.start, to: until);

  return MonthlySummary(
    month: month,
    compared: compared,
    money: money,
    netBefore: takingsBetween(
      rows.moves,
      from: compared.from,
      to: compared.to,
    ).net,
    bedNightsLet: bedNightsSold(nights, first: dates.first, last: dates.last),
    bedNightsAvailable: bedNightsAvailable(
      activeBeds: rows.activeBeds,
      first: dates.first,
      last: dates.last,
    ),
    occupancy: occupancyBetween(
      nights,
      activeBeds: rows.activeBeds,
      first: dates.first,
      last: dates.last,
    ),
    occupancyBefore: occupancyBetween(
      nights,
      activeBeds: rows.activeBeds,
      first: compared.first,
      last: compared.last,
    ),
    categories: [
      for (final c in nightsLetByCategory(
        nights,
        first: dates.first,
        last: dates.last,
      ))
        CategoryReport(name: c.name, nights: c.nights, value: c.value),
    ],
    counts: ReportCounts(
      checkIns: {for (final s in checkIns) s.checkInPaymentId ?? s.id}.length,
      bedsLet: checkIns.length,
      extensions: [
        for (final s in rows.stays)
          if (!s.voided)
            for (final c in s.charges)
              if (c.kind == ChargeKind.extension && inMonth(c.createdAt)) c,
      ].length,
      refunds: money.refundsPaidCount,
      refundsAmount: money.refundsPaid,
      voids: money.voidedCount,
      voidsAmount: money.voided,
      overstays: [
        for (final s in rows.stays)
          if (overstayWithin(
                overstaysOf(s, graceMinutes: rows.graceMinutes, now: now),
                from: month.start,
                to: until,
              ) >
              Duration.zero)
            s,
      ].length,
    ),
  );
}
