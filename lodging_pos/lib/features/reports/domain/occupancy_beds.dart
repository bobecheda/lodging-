/// The owner's Occupancy & beds report (PR 10b, brief "Owner reports (PR
/// 10)", docs/reports.md). Nights come from the rules Today and Money use
/// (`soldNights`, `occupancyBetween`, `nightsLetByCategory`); overstays
/// from the Monthly summary's (`overstayInMonth`). Pure Dart.
library;

import '../../dashboard/domain/dashboard.dart';
import 'overstay.dart';
import 'report_month.dart';
import 'report_rows.dart';

/// One day's bar.
final class DayOccupancy {
  const DayOccupancy({
    required this.date,
    required this.nights,
    required this.percent,
    required this.isToday,
  });

  /// The Nairobi date, as [nairobiDate] gives it.
  final DateTime date;

  /// Bed-nights let that night.
  final int nights;

  /// Null with no beds to let.
  final int? percent;
  final bool isToday;
}

/// One category's nights in the month, over its beds now.
final class CategoryOccupancy {
  const CategoryOccupancy({
    required this.name,
    required this.nights,
    required this.percent,
  });

  final String name;
  final int nights;

  /// Null when no active bed has this category any more.
  final int? percent;
}

/// One bed's nights let in the month.
final class BedNightsLet {
  const BedNightsLet(this.bed, this.nights);

  final ReportBed bed;
  final int nights;
}

/// Occupancy & beds for one month.
final class OccupancyBedsReport {
  const OccupancyBedsReport({
    required this.days,
    required this.busiest,
    required this.quietest,
    required this.categories,
    required this.stays,
    required this.averageNights,
    required this.overstays,
    required this.overstayTotal,
    required this.longestOverstay,
    required this.longestOverstayBed,
    required this.mostLet,
    required this.leastLet,
  });

  /// The 1st to today while current, else every day.
  final List<DayOccupancy> days;

  /// `DateTime.monday` … `DateTime.sunday`; null with no nights let.
  final int? busiest;
  final int? quietest;

  /// Most nights first.
  final List<CategoryOccupancy> categories;

  /// Stays checked in during the month (voided ones left out), and their
  /// average nights; null with none.
  final int stays;
  final double? averageNights;

  /// Stays that overstayed in the month, their hours in it, and the
  /// longest one (with its bed's name).
  final int overstays;
  final Duration overstayTotal;
  final Duration? longestOverstay;
  final String? longestOverstayBed;

  /// Up to five beds each; no bed in both.
  final List<BedNightsLet> mostLet;
  final List<BedNightsLet> leastLet;
}

/// Occupancy & beds for [month] at [now].
OccupancyBedsReport occupancyAndBeds(
  ReportRows rows,
  ReportMonth month, {
  required DateTime now,
}) {
  final (:first, :last) = month.dates(now);
  final nights = [for (final s in rows.stays) s.nights];
  final today = month.isCurrent(now) ? nairobiDate(now) : null;

  final days = [
    for (var d = first; !d.isAfter(last); d = d.add(const Duration(days: 1)))
      DayOccupancy(
        date: d,
        nights: bedNightsSold(nights, first: d, last: d),
        percent: occupancyBetween(
          nights,
          activeBeds: rows.activeBeds,
          first: d,
          last: d,
        ),
        isToday: d == today,
      ),
  ];
  final (busiest, quietest) = _weekdays(days);

  final bedsIn = <String, int>{};
  for (final b in rows.beds) {
    bedsIn[b.categoryName] = (bedsIn[b.categoryName] ?? 0) + 1;
  }
  final let = {
    for (final c in nightsLetByCategory(nights, first: first, last: last))
      c.name: c.nights,
  };
  final categories =
      [
        for (final name in {...bedsIn.keys, ...let.keys})
          CategoryOccupancy(
            name: name,
            nights: let[name] ?? 0,
            percent: bedsIn[name] == null
                ? null
                : occupancyPercent(
                    sold: let[name] ?? 0,
                    available: bedNightsAvailable(
                      activeBeds: bedsIn[name]!,
                      first: first,
                      last: last,
                    ),
                  ),
          ),
      ]..sort(
        (a, b) => b.nights != a.nights
            ? b.nights.compareTo(a.nights)
            : a.name.compareTo(b.name),
      );

  final from = month.start;
  final until = month.until(now);
  final checkedIn = [
    for (final s in rows.stays)
      if (!s.voided &&
          !s.checkInAt.isBefore(from) &&
          s.checkInAt.isBefore(until))
        s,
  ];
  final stayNights = checkedIn.fold(
    0,
    (sum, s) => sum + soldNights(s.nights).length,
  );

  final bedNames = {for (final b in rows.beds) b.id: b.name};
  var overstays = 0;
  var total = Duration.zero;
  Duration? longest;
  String? longestBed;
  for (final s in rows.stays) {
    final d = overstayInMonth(
      s,
      month,
      graceMinutes: rows.graceMinutes,
      now: now,
    );
    if (d <= Duration.zero) continue;
    overstays++;
    total += d;
    if (longest == null || d > longest) {
      longest = d;
      longestBed = bedNames[s.bedId];
    }
  }

  final perBed = <String, int>{};
  for (final s in rows.stays) {
    for (final d in soldNightDates(s.nights)) {
      if (!d.isBefore(first) && !d.isAfter(last)) {
        perBed[s.bedId] = (perBed[s.bedId] ?? 0) + 1;
      }
    }
  }
  final byNights =
      [for (final b in rows.beds) BedNightsLet(b, perBed[b.id] ?? 0)]..sort(
        (a, b) => b.nights != a.nights
            ? b.nights.compareTo(a.nights)
            : a.bed.name.compareTo(b.bed.name),
      );
  // Ten beds or fewer: split them, so none shows twice.
  final most = byNights.length >= 10 ? 5 : (byNights.length + 1) ~/ 2;
  final rest = byNights.sublist(most)
    ..sort(
      (a, b) => a.nights != b.nights
          ? a.nights.compareTo(b.nights)
          : a.bed.name.compareTo(b.bed.name),
    );

  return OccupancyBedsReport(
    days: days,
    busiest: busiest,
    quietest: quietest,
    categories: categories,
    stays: checkedIn.length,
    averageNights: checkedIn.isEmpty ? null : stayNights / checkedIn.length,
    overstays: overstays,
    overstayTotal: total,
    longestOverstay: longest,
    longestOverstayBed: longestBed,
    mostLet: byNights.take(most).toList(),
    leastLet: rest.take(5).toList(),
  );
}

/// The weekdays with the most and fewest nights a day on average; ties go
/// to the earlier weekday (Monday first). Neither with no nights let.
(int?, int?) _weekdays(List<DayOccupancy> days) {
  if (days.every((d) => d.nights == 0)) return (null, null);
  final sum = <int, int>{};
  final count = <int, int>{};
  for (final d in days) {
    sum[d.date.weekday] = (sum[d.date.weekday] ?? 0) + d.nights;
    count[d.date.weekday] = (count[d.date.weekday] ?? 0) + 1;
  }
  final weekdays = count.keys.toList()..sort();
  double average(int w) => sum[w]! / count[w]!;
  var busiest = weekdays.first;
  var quietest = weekdays.first;
  for (final w in weekdays) {
    if (average(w) > average(busiest)) busiest = w;
    if (average(w) < average(quietest)) quietest = w;
  }
  return (busiest, quietest);
}

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "Friday" for `DateTime.friday`.
String weekdayName(int weekday) => _weekdayNames[weekday - 1];

/// "2.5 nights", "1 night", or "—" with no stays.
String averageNightsLine(double? nights) {
  if (nights == null) return '—';
  final rounded = (nights * 10).round() / 10;
  final text = rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toStringAsFixed(1);
  return '$text ${rounded == 1 ? 'night' : 'nights'}';
}

/// "4 h 30 min", "3 h", "20 min".
String hoursLine(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}
