/// Overstays for the owner's reports (docs/reports.md, 1). Pure Dart.
library;

import '../../stays/domain/stay_rules.dart';
import 'report_month.dart';
import 'report_rows.dart';

/// A time a guest was in a bed past paid-until plus the grace period.
typedef OverstaySpan = ({DateTime from, DateTime to});

/// [stay]'s overstays: each starts at a paid-until plus [graceMinutes] and
/// ends at the first of the extension or late-checkout charge that covered
/// it, the checkout, the stay's void, or [now] (still in the bed). An
/// extension made within the grace period makes none.
List<OverstaySpan> overstaysOf(
  ReportStay stay, {
  required int graceMinutes,
  required DateTime now,
}) {
  if (stay.charges.isEmpty) return const [];
  final grace = Duration(minutes: graceMinutes);
  var cap = now;
  for (final end in [stay.checkedOutAt, stay.voidedAt]) {
    if (end != null && end.isBefore(cap)) cap = end;
  }
  final out = <OverstaySpan>[];
  void add(DateTime from, DateTime to) {
    final end = to.isAfter(cap) ? cap : to;
    if (end.isAfter(from)) out.add((from: from, to: end));
  }

  final charges = [...stay.charges]
    ..sort((a, b) => a.periodStart.compareTo(b.periodStart));
  var paidUntil = charges.first.periodEnd;
  for (final c in charges) {
    // Each later charge starts at the paid-until it moved on from.
    if (c.kind != ChargeKind.checkIn) {
      add(c.periodStart.add(grace), c.createdAt);
    }
    if (c.periodEnd.isAfter(paidUntil)) paidUntil = c.periodEnd;
  }
  add(paidUntil.add(grace), cap);
  return out;
}

/// How much of [spans] falls at or after [from] and before [to].
Duration overstayWithin(
  Iterable<OverstaySpan> spans, {
  required DateTime from,
  required DateTime to,
}) {
  var total = Duration.zero;
  for (final s in spans) {
    final a = s.from.isBefore(from) ? from : s.from;
    final b = s.to.isAfter(to) ? to : s.to;
    if (b.isAfter(a)) total += b.difference(a);
  }
  return total;
}

/// How long [stay] overstayed inside [month] at [now]: the Monthly
/// summary's count and Occupancy & beds' hours both come from here.
Duration overstayInMonth(
  ReportStay stay,
  ReportMonth month, {
  required int graceMinutes,
  required DateTime now,
}) => overstayWithin(
  overstaysOf(stay, graceMinutes: graceMinutes, now: now),
  from: month.start,
  to: month.until(now),
);
