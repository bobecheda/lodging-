/// The months of the owner's reports (PR 10, docs/reports.md): Nairobi
/// calendar months, the current one "to date". Pure Dart.
library;

import '../../../core/clock/nairobi.dart';
import '../../dashboard/domain/dashboard.dart';

/// A Nairobi calendar month.
final class ReportMonth {
  const ReportMonth(this.year, this.month);

  /// The month [utc] falls in, in Nairobi.
  factory ReportMonth.of(DateTime utc) {
    final t = toNairobi(utc);
    return ReportMonth(t.year, t.month);
  }

  final int year;

  /// 1–12.
  final int month;

  /// Nairobi midnight on the 1st, as UTC.
  DateTime get start => nairobiInstant(year, month, 1);

  /// The next month's start (UTC): the end, exclusive.
  DateTime get end => next.start;

  ReportMonth get previous =>
      month == 1 ? ReportMonth(year - 1, 12) : ReportMonth(year, month - 1);

  ReportMonth get next =>
      month == 12 ? ReportMonth(year + 1, 1) : ReportMonth(year, month + 1);

  /// [now] is in this month: its figures run to [now], not its end.
  bool isCurrent(DateTime now) => this == ReportMonth.of(now);

  /// Where the month's money stops: [now] while current, else its end.
  DateTime until(DateTime now) => isCurrent(now) ? now : end;

  /// The Nairobi dates whose nights count: the 1st to today while
  /// current (tonight included, as Today's This month), else every day.
  ({DateTime first, DateTime last}) dates(DateTime now) => (
    first: nairobiDate(start),
    last: nairobiDate(isCurrent(now) ? now : end.subtract(_instant)),
  );

  /// "December 2026".
  String get name => '${monthName(start)} $year';

  /// "December 2026 (to date)" while current.
  String label(DateTime now) => isCurrent(now) ? '$name (to date)' : name;

  /// "2026-12", for keys.
  String get code => '$year-${month.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is ReportMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => code;
}

const _instant = Duration(microseconds: 1);

/// What [month] is compared with (docs/reports.md, 5): while current, last
/// month up to the same moment ([sameMomentLastMonth], as Money and Today);
/// a past month, the whole month before.
final class ReportComparison {
  const ReportComparison({
    required this.from,
    required this.to,
    required this.first,
    required this.last,
    required this.month,
  });

  factory ReportComparison.of(ReportMonth month, DateTime now) {
    if (month.isCurrent(now)) {
      final point = sameMomentLastMonth(now);
      return ReportComparison(
        from: monthStart(point),
        to: point,
        first: nairobiDate(monthStart(point)),
        last: nairobiDate(point),
        month: month.previous,
      );
    }
    final before = month.previous;
    final dates = before.dates(now);
    return ReportComparison(
      from: before.start,
      to: before.end,
      first: dates.first,
      last: dates.last,
      month: before,
    );
  }

  /// The money span (UTC, [to] exclusive).
  final DateTime from;
  final DateTime to;

  /// The Nairobi dates whose nights count.
  final DateTime first;
  final DateTime last;

  /// The month compared with, for "vs November".
  final ReportMonth month;
}

/// The months to pick from, newest first: this month back to the month of
/// [firstData] (the first payment); just this month with none.
List<ReportMonth> reportMonths({
  required DateTime? firstData,
  required DateTime now,
}) {
  final last = ReportMonth.of(now);
  var first = firstData == null ? last : ReportMonth.of(firstData);
  if (first.start.isAfter(last.start)) first = last;
  return [for (var m = last; !m.start.isBefore(first.start); m = m.previous) m];
}
