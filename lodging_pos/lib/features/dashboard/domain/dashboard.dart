/// The owner's Today (desk now, phone in sprint 2): the four cards' figures.
/// Pure Dart, so the phone app reuses them. Days are Nairobi calendar days,
/// midnight to midnight; money is whole KES.
library;

import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../bed_board/domain/bed_board.dart';
import '../../payments/domain/payment_rules.dart';
import '../../price_requests/domain/price_request.dart';

// ── Days ─────────────────────────────────────────────────────────────────

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
  'Saturday', 'Sunday',
];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Nairobi midnight starting the day of [utc] (as UTC).
DateTime dayStart(DateTime utc) {
  final t = toNairobi(utc);
  return nairobiInstant(t.year, t.month, t.day);
}

/// Nairobi midnight starting the 1st of [utc]'s month (as UTC).
DateTime monthStart(DateTime utc) {
  final t = toNairobi(utc);
  return nairobiInstant(t.year, t.month, 1);
}

/// The same wall-clock moment one month before [utc], on the same day of
/// the month, or the last day of a shorter month (31 Oct → 30 Sep).
DateTime sameMomentLastMonth(DateTime utc) {
  final t = toNairobi(utc);
  final lastDay = DateTime.utc(t.year, t.month, 0).day; // of the month before
  final day = t.day < lastDay ? t.day : lastDay;
  return nairobiInstant(t.year, t.month - 1, day, t.hour, t.minute, t.second);
}

/// Nairobi midnight starting the Monday of [utc]'s week (as UTC).
DateTime weekStart(DateTime utc) {
  final t = toNairobi(utc);
  return nairobiInstant(t.year, t.month, t.day - (t.weekday - 1));
}

/// The same wall-clock moment 7 Nairobi days before [utc].
DateTime sameMomentLastWeek(DateTime utc) => addNairobiDays(utc, -7);

/// "Wednesday 21 October": Today's date line.
String formatLongDate(DateTime utc) {
  final t = toNairobi(utc);
  return '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';
}

/// "October": in the This month card's heading.
String monthName(DateTime utc) => _months[toNairobi(utc).month - 1];

// ── Money ────────────────────────────────────────────────────────────────

/// A payment received, or a refund paid out, for the money cards.
final class MoneyMove {
  const MoneyMove({
    required this.at,
    required this.amount,
    required this.method,
    required this.isPayout,
    this.voided = false,
  });

  /// UTC: when the payment was received, or the refund paid out.
  final DateTime at;

  /// Whole KES, always positive; a payout counts against the takings.
  final int amount;
  final PaymentMethod method;
  final bool isPayout;

  /// Voided payments and payouts don't count (BR-11).
  final bool voided;
}

/// Net takings, by method: payments − refunds paid − anything voided.
final class Takings {
  const Takings({required this.cash, required this.mpesa});

  final int cash;
  final int mpesa;
  int get net => cash + mpesa;
}

/// Net takings of [moves] at or after [from] and before [to].
Takings takingsBetween(
  Iterable<MoneyMove> moves, {
  required DateTime from,
  required DateTime to,
}) {
  var cash = 0;
  var mpesa = 0;
  for (final m in moves) {
    if (m.voided || m.at.isBefore(from) || !m.at.isBefore(to)) continue;
    final signed = m.isPayout ? -m.amount : m.amount;
    switch (m.method) {
      case PaymentMethod.cash:
        cash += signed;
      case PaymentMethod.paybill:
        mpesa += signed;
    }
  }
  return Takings(cash: cash, mpesa: mpesa);
}

/// Today's money: today so far, against the same weekday last week up to
/// the same time (a half day compared with a whole day misleads).
final class TodaysMoney {
  const TodaysMoney({required this.today, required this.lastWeek});

  final Takings today;

  /// Net, same weekday last week, midnight to this time of day.
  final int lastWeek;
}

TodaysMoney todaysMoney(Iterable<MoneyMove> moves, DateTime now) {
  final weekAgo = sameMomentLastWeek(now);
  return TodaysMoney(
    today: takingsBetween(moves, from: dayStart(now), to: now),
    lastWeek: takingsBetween(moves, from: dayStart(weekAgo), to: weekAgo).net,
  );
}

// ── The Money screen ────────────────────────────────────────────────────

/// The owner's Money screen periods (Figma "04 Money").
enum MoneyPeriod { today, week, month }

/// Where [period] starts for [now] (Nairobi midnight, as UTC).
DateTime periodStart(MoneyPeriod period, DateTime now) => switch (period) {
  MoneyPeriod.today => dayStart(now),
  MoneyPeriod.week => weekStart(now),
  MoneyPeriod.month => monthStart(now),
};

/// The moment [period] is compared at: the same time last week (today and
/// this week) or the same point last month ([sameMomentLastMonth]).
DateTime periodPointBefore(MoneyPeriod period, DateTime now) =>
    switch (period) {
      MoneyPeriod.today || MoneyPeriod.week => sameMomentLastWeek(now),
      MoneyPeriod.month => sameMomentLastMonth(now),
    };

/// The Nairobi dates [period] covers so far, today included (as returned by
/// [nairobiDate]).
({DateTime first, DateTime last}) periodDates(
  MoneyPeriod period,
  DateTime now,
) => (first: nairobiDate(periodStart(period, now)), last: nairobiDate(now));

/// A period's money so far: what came in, what went back out as refunds,
/// net by method (payments − refunds paid − anything voided, as
/// [takingsBetween]), and the same span before it.
final class PeriodMoney {
  const PeriodMoney({
    required this.period,
    required this.now,
    required this.takings,
    required this.received,
    required this.refundsPaid,
    required this.voided,
    required this.before,
  });

  final MoneyPeriod period;
  final DateTime now;

  /// Net, by method.
  final Takings takings;

  /// Payments received, not voided.
  final int received;

  /// Refunds paid out, not voided.
  final int refundsPaid;

  /// Payments voided in the period: shown, never counted.
  final int voided;

  /// Net over the same span before ([periodPointBefore]).
  final int before;

  int get net => takings.net;

  /// "October so far · net".
  String get title => switch (period) {
    MoneyPeriod.today => 'Today so far · net',
    MoneyPeriod.week => 'This week so far · net',
    MoneyPeriod.month => '${monthName(now)} so far · net',
  };

  /// "Same point in September".
  String get beforeLabel {
    final point = toNairobi(periodPointBefore(period, now));
    return switch (period) {
      MoneyPeriod.today => 'Same time last ${_weekdays[point.weekday - 1]}',
      MoneyPeriod.week => 'Same point last week',
      MoneyPeriod.month => 'Same point in ${_months[point.month - 1]}',
    };
  }

  /// "Cash vs M-Pesa · October".
  String get splitTitle {
    final when = switch (period) {
      MoneyPeriod.today => 'today',
      MoneyPeriod.week => 'this week',
      MoneyPeriod.month => monthName(now),
    };
    return 'Cash vs M-Pesa · $when';
  }

  /// Whole percent of the net taken in cash; null with no net to share.
  int? get cashPercent => net <= 0
      ? null
      : (takings.cash * 100 / net).round().clamp(0, 100).toInt();

  int? get mpesaPercent => switch (cashPercent) {
    final cash? => 100 - cash,
    null => null,
  };
}

/// The money of [moves] at or after [from] and before [to], by the money's
/// own date: Money's period, Today's This month and the owner's monthly
/// report all count it here (one rule).
final class MoneyIn {
  const MoneyIn({
    required this.takings,
    required this.received,
    required this.refundsPaid,
    required this.refundsPaidCount,
    required this.voided,
    required this.voidedCount,
  });

  /// Net, by method (as [takingsBetween]).
  final Takings takings;

  /// Payments received, not voided.
  final int received;

  /// Refunds paid out, not voided, and how many.
  final int refundsPaid;
  final int refundsPaidCount;

  /// Payments voided: shown, never counted; and how many.
  final int voided;
  final int voidedCount;

  int get net => takings.net;
}

MoneyIn moneyIn(
  Iterable<MoneyMove> moves, {
  required DateTime from,
  required DateTime to,
}) {
  var received = 0;
  var refundsPaid = 0;
  var refundsPaidCount = 0;
  var voided = 0;
  var voidedCount = 0;
  for (final m in moves) {
    if (m.at.isBefore(from) || !m.at.isBefore(to)) continue;
    switch (m) {
      case MoneyMove(voided: true, isPayout: false):
        voided += m.amount;
        voidedCount++;
      case MoneyMove(voided: true):
        break;
      case MoneyMove(isPayout: true):
        refundsPaid += m.amount;
        refundsPaidCount++;
      default:
        received += m.amount;
    }
  }
  return MoneyIn(
    takings: takingsBetween(moves, from: from, to: to),
    received: received,
    refundsPaid: refundsPaid,
    refundsPaidCount: refundsPaidCount,
    voided: voided,
    voidedCount: voidedCount,
  );
}

PeriodMoney periodMoney(
  Iterable<MoneyMove> moves,
  MoneyPeriod period,
  DateTime now,
) {
  final from = periodStart(period, now);
  final point = periodPointBefore(period, now);
  final money = moneyIn(moves, from: from, to: now);
  return PeriodMoney(
    period: period,
    now: now,
    takings: money.takings,
    received: money.received,
    refundsPaid: money.refundsPaid,
    voided: money.voided,
    before: takingsBetween(
      moves,
      from: periodStart(period, point),
      to: point,
    ).net,
  );
}

/// One day's net (Nairobi day).
final class DayNet {
  const DayNet(this.day, this.net);

  /// The Nairobi date, as [nairobiDate] returns it.
  final DateTime day;
  final int net;
}

/// Net for each of the last [days] Nairobi days, oldest first, today (so
/// far) last.
List<DayNet> dailyNet(
  Iterable<MoneyMove> moves,
  DateTime now, {
  int days = 14,
}) {
  final out = <DayNet>[];
  for (var i = days - 1; i >= 0; i--) {
    final start = dayStart(addNairobiDays(now, -i));
    final end = i == 0 ? now : dayStart(addNairobiDays(now, -i + 1));
    out.add(
      DayNet(
        nairobiDate(start),
        takingsBetween(moves, from: start, to: end).net,
      ),
    );
  }
  return out;
}

String _dayDate(DateTime date) =>
    formatDayDate(nairobiInstant(date.year, date.month, date.day, 12));

/// "Tue 20 Oct · KES 26,100": a day as text, under the chart.
String dayLine(DayNet d) => '${_dayDate(d.day)} · ${formatKes(d.net)}';

/// "Best day: Tue 20 Oct, KES 26,100. Today so far: KES 18,400."
String dailySummary(List<DayNet> days) {
  if (days.every((d) => d.net == 0)) {
    return 'Nothing taken in the last ${days.length} days.';
  }
  final best = days.reduce((a, b) => b.net > a.net ? b : a);
  return 'Best day: ${_dayDate(best.day)}, ${formatKes(best.net)}. '
      'Today so far: ${formatKes(days.last.net)}.';
}

/// "▲ 12% vs last Wednesday (KES 16,400)". The arrow is never coloured.
String vsLastWeekLine(TodaysMoney money, DateTime now) {
  final day = 'last ${_weekdays[toNairobi(now).weekday - 1]}';
  final before = money.lastWeek;
  final change = _percentChange(money.today.net, before);
  if (change == null) return 'Nothing taken by now $day';
  return '${_arrowed(change, '%')} vs $day (${formatKes(before)})';
}

/// "▲ 8% vs 21 Sep": This month's revenue line.
String vsLastMonthRevenueLine(int now, int before, DateTime lastMonthPoint) {
  final t = toNairobi(lastMonthPoint);
  final when = '${t.day} ${_monthsShort[t.month - 1]}';
  final change = _percentChange(now, before);
  if (change == null) return 'Nothing taken by $when';
  return '${_arrowed(change, '%')} vs $when';
}

/// Whole-percent change, or null when there is nothing to compare with.
int? _percentChange(int now, int before) {
  if (before <= 0) return null;
  return ((now - before) * 100 / before).round();
}

/// "▲ 8% vs November" (or "▼", or "Same"); [empty] when [before] is
/// nothing to compare with.
String percentChangeLine(
  int now,
  int before, {
  required String vs,
  required String empty,
}) => switch (_percentChange(now, before)) {
  final change? => '${_arrowed(change, '%')} vs $vs',
  null => empty,
};

/// "▼ 3 pts vs November"; [empty] when either side has no beds.
String pointsChangeLine(
  int? now,
  int? before, {
  required String vs,
  required String empty,
}) => now == null || before == null
    ? empty
    : '${_arrowed(now - before, ' pts')} vs $vs';

String _arrowed(int change, String unit) => switch (change) {
  0 => 'Same',
  > 0 => '▲ $change$unit',
  _ => '▼ ${-change}$unit',
};

// ── Beds ─────────────────────────────────────────────────────────────────

/// Beds right now, from the bed board's statuses (open rooms' active beds).
final class BedsNow {
  const BedsNow({
    required this.occupied,
    required this.overstay,
    required this.toClean,
    required this.ready,
  });

  factory BedsNow.fromCounts(Map<BoardStatus, int> counts) => BedsNow(
    occupied: counts[BoardStatus.occupied] ?? 0,
    overstay: counts[BoardStatus.overstay] ?? 0,
    toClean: counts[BoardStatus.toClean] ?? 0,
    ready: counts[BoardStatus.ready] ?? 0,
  );

  final int occupied;
  final int overstay;
  final int toClean;
  final int ready;

  int get total => occupied + overstay + toClean + ready;

  /// A guest is in the bed: occupied or overstaying.
  int get inUse => occupied + overstay;

  /// Whole percent of beds in use; null with no beds.
  int? get percentInUse => total == 0 ? null : (inUse * 100 / total).round();
}

// ── Occupancy ────────────────────────────────────────────────────────────

/// One stay's nights for occupancy: its charges, whether it was voided, and
/// how many nights a refund took back (unless the refund was rejected).
final class StayNights {
  const StayNights({
    required this.charges,
    this.voided = false,
    this.refundedNights = 0,
  });

  final List<ChargeNights> charges;
  final bool voided;

  /// The stay's last nights, not used (BR-8); not sold.
  final int refundedNights;
}

/// A charge's nights: [nights] ending at [periodEnd] (10:00), of
/// [categoryName] at the stay's locked [pricePerNight].
final class ChargeNights {
  const ChargeNights({
    required this.nights,
    required this.periodEnd,
    required this.categoryName,
    required this.pricePerNight,
  });
  final int nights;
  final DateTime periodEnd;
  final String categoryName;
  final int pricePerNight;
}

/// One sold night: its Nairobi date and the charge it was sold by.
typedef SoldNight = ({DateTime date, ChargeNights charge});

/// The stay's sold nights, by date: only nights charged (an overstay the
/// desk hasn't charged yet isn't sold). A night ending at 10:00 on Friday
/// is Thursday's night. The refunded nights (the last ones) are left out;
/// a voided stay has none.
List<SoldNight> soldNights(StayNights stay) {
  if (stay.voided) return const [];
  final nights = <SoldNight>[];
  for (final c in stay.charges) {
    final end = toNairobi(c.periodEnd);
    for (var i = c.nights; i >= 1; i--) {
      nights.add((
        date: DateTime.utc(end.year, end.month, end.day - i),
        charge: c,
      ));
    }
  }
  nights.sort((a, b) => a.date.compareTo(b.date));
  final keep = nights.length - stay.refundedNights;
  return nights.sublist(0, keep < 0 ? 0 : keep);
}

/// The Nairobi dates of [soldNights].
List<DateTime> soldNightDates(StayNights stay) => [
  for (final n in soldNights(stay)) n.date,
];

/// One category's nights let in a period: how many, and their value at
/// each stay's locked price.
final class CategoryNights {
  const CategoryNights({
    required this.name,
    required this.nights,
    required this.value,
  });

  final String name;
  final int nights;

  /// Whole KES.
  final int value;

  /// "210 bed-nights".
  String get line => '$nights ${nights == 1 ? 'bed-night' : 'bed-nights'}';
}

/// "By category · nights let" (Figma "04 Money"): the nights sold on the
/// Nairobi dates [first] to [last] by category, most valuable first. The
/// value of nights stayed, not money received, so it doesn't add up to the
/// period's net.
List<CategoryNights> nightsLetByCategory(
  Iterable<StayNights> stays, {
  required DateTime first,
  required DateTime last,
}) {
  final nights = <String, int>{};
  final value = <String, int>{};
  for (final stay in stays) {
    for (final n in soldNights(stay)) {
      if (n.date.isBefore(first) || n.date.isAfter(last)) continue;
      final name = n.charge.categoryName;
      nights[name] = (nights[name] ?? 0) + 1;
      value[name] = (value[name] ?? 0) + n.charge.pricePerNight;
    }
  }
  return [
    for (final name in nights.keys)
      CategoryNights(name: name, nights: nights[name]!, value: value[name]!),
  ]..sort(
    (a, b) => b.value != a.value
        ? b.value.compareTo(a.value)
        : a.name.compareTo(b.name),
  );
}

/// Bed-nights sold on the Nairobi dates [first] to [last] (inclusive; both
/// as returned by [nairobiDate]).
int bedNightsSold(
  Iterable<StayNights> stays, {
  required DateTime first,
  required DateTime last,
}) {
  var sold = 0;
  for (final stay in stays) {
    for (final d in soldNightDates(stay)) {
      if (!d.isBefore(first) && !d.isAfter(last)) sold++;
    }
  }
  return sold;
}

/// The Nairobi date of [utc], as a UTC midnight to compare by.
DateTime nairobiDate(DateTime utc) {
  final t = toNairobi(utc);
  return DateTime.utc(t.year, t.month, t.day);
}

/// The bed-nights there were to let on the Nairobi dates [first] to
/// [last]: today's active beds × the days. Beds and rooms keep no opening
/// or closing dates, so a month in which beds were added or closed is
/// counted with today's beds (docs/reports.md). Today's This month and the
/// owner's monthly report both count here.
int bedNightsAvailable({
  required int activeBeds,
  required DateTime first,
  required DateTime last,
}) => activeBeds * (last.difference(first).inDays + 1);

/// Occupancy: bed-nights sold ÷ [available], as a whole percent, or null
/// with nothing to let.
int? occupancyPercent({required int sold, required int available}) {
  if (available <= 0) return null;
  return (sold * 100 / available).round();
}

/// Occupancy on the Nairobi dates [first] to [last] (one rule for Today
/// and the reports).
int? occupancyBetween(
  Iterable<StayNights> stays, {
  required int activeBeds,
  required DateTime first,
  required DateTime last,
}) => occupancyPercent(
  sold: bedNightsSold(stays, first: first, last: last),
  available: bedNightsAvailable(
    activeBeds: activeBeds,
    first: first,
    last: last,
  ),
);

// ── This month ───────────────────────────────────────────────────────────

/// This month so far against the same point last month.
final class ThisMonth {
  const ThisMonth({
    required this.revenue,
    required this.revenueLastMonth,
    required this.lastMonthPoint,
    required this.occupancy,
    required this.occupancyLastMonth,
  });

  final int revenue;
  final int revenueLastMonth;

  /// The moment last month the figures are compared at.
  final DateTime lastMonthPoint;
  final int? occupancy;
  final int? occupancyLastMonth;

  String get revenueLine =>
      vsLastMonthRevenueLine(revenue, revenueLastMonth, lastMonthPoint);

  /// "▼ 3 pts vs Sep".
  String get occupancyLine {
    final month = _monthsShort[toNairobi(lastMonthPoint).month - 1];
    return pointsChangeLine(
      occupancy,
      occupancyLastMonth,
      vs: month,
      empty: 'No beds to compare',
    );
  }
}

/// This month's figures at [now]: net revenue from the 1st to now, and
/// occupancy over the nights from the 1st to today; last month the same,
/// up to [sameMomentLastMonth].
ThisMonth thisMonth({
  required Iterable<MoneyMove> moves,
  required Iterable<StayNights> stays,
  required int activeBeds,
  required DateTime now,
}) {
  final then = sameMomentLastMonth(now);
  int occupancyFor(DateTime at) =>
      occupancyBetween(
        stays,
        activeBeds: activeBeds,
        first: nairobiDate(monthStart(at)),
        last: nairobiDate(at),
      ) ??
      -1;

  final occupancy = occupancyFor(now);
  final occupancyBefore = occupancyFor(then);
  return ThisMonth(
    revenue: takingsBetween(moves, from: monthStart(now), to: now).net,
    revenueLastMonth: takingsBetween(
      moves,
      from: monthStart(then),
      to: then,
    ).net,
    lastMonthPoint: then,
    occupancy: occupancy < 0 ? null : occupancy,
    occupancyLastMonth: occupancyBefore < 0 ? null : occupancyBefore,
  );
}

// ── Needs your attention ─────────────────────────────────────────────────

/// A refund waiting for the owner's decision (BR-8a).
final class RefundAwaiting {
  const RefundAwaiting({
    required this.refundId,
    required this.guestName,
    required this.roomNumber,
    required this.bedLabel,
    required this.nights,
    required this.amount,
    required this.requestedBy,
    required this.requestedAt,
  });

  final String refundId;
  final String guestName;
  final String roomNumber;
  final String bedLabel;
  final int nights;
  final int amount;

  /// The requester's name.
  final String requestedBy;

  /// UTC.
  final DateTime requestedAt;

  /// "Peter Kamau · Room 5 B · 3 nights".
  String get subtitle =>
      '$guestName · Room $roomNumber $bedLabel · '
      '$nights ${nights == 1 ? 'night' : 'nights'}';
}

/// A price change the supervisor asked for, waiting for the owner (BR-2).
final class PriceAwaiting {
  const PriceAwaiting({
    required this.requestId,
    required this.categoryName,
    required this.oldPrice,
    required this.newPrice,
    required this.requestedBy,
    required this.requestedByRole,
    required this.requestedAt,
  });

  final String requestId;
  final String categoryName;
  final int oldPrice;
  final int newPrice;

  /// The requester's full name.
  final String requestedBy;

  /// As stored: `supervisor`.
  final String requestedByRole;

  /// UTC.
  final DateTime requestedAt;

  /// "Deluxe: 700 → 750".
  String get title =>
      '$categoryName: ${formatKesPlain(oldPrice)} → '
      '${formatKesPlain(newPrice)}';

  /// "From Grace (supervisor) · today 09:15", as seen at [now].
  String subtitle(DateTime now) =>
      'From ${requestedBy.split(' ').first} ($requestedByRole) · '
      '${formatWhen(requestedAt, now: now)}';

  /// "+50": the change a night.
  String get change => formatPriceChange(newPrice - oldPrice);
}

/// An active stay's charges, for the voided-payment row: each charge's
/// receipt, its amount for this bed, and whether that payment was voided.
final class ActiveStayCharges {
  const ActiveStayCharges({
    required this.stayId,
    required this.roomNumber,
    required this.bedLabel,
    required this.charges,
    this.paymentIds = const {},
  });

  final String stayId;
  final String roomNumber;
  final String bedLabel;
  final List<({String receiptNumber, int amount, bool paymentVoided})> charges;

  /// Each receipt's payment id, by receipt number: the desk's only (v2 PR
  /// 8b, Today's row opens the voided receipt); the phone gives none.
  final Map<String, String> paymentIds;
}

/// A guest still in a bed whose payment was voided (AD-7): nights with no
/// money behind them, until the stay is voided and checked in again.
final class UnpaidStay {
  const UnpaidStay({
    required this.stayId,
    required this.roomNumber,
    required this.bedLabel,
    required this.receipts,
    required this.amount,
    this.voidedPaymentId,
  });

  /// The latest voided receipt's payment id, on the desk: Today's row
  /// opens it (v2 PR 8b). Null on the phone.
  final String? voidedPaymentId;

  final String stayId;
  final String roomNumber;
  final String bedLabel;

  /// The voided receipts, in charge order.
  final List<String> receipts;

  /// This bed's voided charges, whole KES.
  final int amount;

  String get title => 'Guest in bed, payment voided';

  /// `Room 4 · Bed A · R-000041 voided`.
  String get subtitle =>
      'Room $roomNumber · Bed $bedLabel · ${receipts.join(', ')} voided';

  String get figure => formatKes(amount);
}

/// The active stays with a voided payment; pass active, unvoided stays.
List<UnpaidStay> unpaidStays(Iterable<ActiveStayCharges> stays) => [
  for (final s in stays)
    if (s.charges.any((c) => c.paymentVoided))
      UnpaidStay(
        stayId: s.stayId,
        roomNumber: s.roomNumber,
        bedLabel: s.bedLabel,
        receipts: [
          for (final c in s.charges)
            if (c.paymentVoided) c.receiptNumber,
        ],
        amount: s.charges
            .where((c) => c.paymentVoided)
            .fold(0, (sum, c) => sum + c.amount),
        voidedPaymentId:
            s.paymentIds[s.charges
                .lastWhere((c) => c.paymentVoided)
                .receiptNumber],
      ),
];

/// The row for void rows the cloud refused, held on the desk (AD-7), or
/// null for none.
({String title, String subtitle, String figure})? heldVoidsRow(int count) =>
    count == 0
    ? null
    : (
        title: count == 1
            ? 'Record not in the cloud'
            : '$count records not in the cloud',
        subtitle: count == 1
            ? 'The cloud refused a void or drawer count; the desk keeps it'
            : 'The cloud refused them; the desk keeps them',
        figure: '$count',
      );
