/// The owner's report as a document (PR 10c, brief "Owner reports (PR
/// 10)": Download PDF): the three reports' figures as titled sections of
/// lines, in the words the screen uses, for the PDF to lay out. Pure Dart:
/// what the PDF says is tested here, without reading a PDF.
library;

import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import 'cash_staff.dart';
import 'monthly_summary.dart';
import 'occupancy_beds.dart';

/// One thing in a card.
sealed class ReportItem {
  const ReportItem();

  /// Its words, for the font check.
  Iterable<String> get texts;
}

/// A label, its figure on the right, and words under the label.
final class ReportLine extends ReportItem {
  const ReportLine(
    this.label,
    this.value, {
    this.detail,
    this.strong = false,
    this.indent = false,
  });

  final String label;
  final String value;
  final String? detail;

  /// A hero figure (the net) or a person's name.
  final bool strong;

  /// Under the line before it (a person's counts and shifts).
  final bool indent;

  @override
  Iterable<String> get texts => [label, value, ?detail];

  @override
  String toString() => '$label | $value${detail == null ? '' : ' | $detail'}';
}

/// A small heading inside a card ("Most let", "Shifts").
final class ReportSubheading extends ReportItem {
  const ReportSubheading(this.text);

  final String text;

  @override
  Iterable<String> get texts => [text];
}

/// A sentence on its own ("No nights let this month.").
final class ReportNote extends ReportItem {
  const ReportNote(this.text);

  final String text;

  @override
  Iterable<String> get texts => [text];
}

/// One day's bar: its date ("Fri 23 Oct"), its percent (null: no beds),
/// and whether it is today.
typedef ReportDayBar = ({String day, int? percent, bool today});

/// The occupancy chart: a bar a day, the first and last day under it.
final class ReportBars extends ReportItem {
  const ReportBars(this.days, {required this.first, required this.last});

  final List<ReportDayBar> days;
  final String first;
  final String last;

  @override
  Iterable<String> get texts => [first, last];
}

/// A titled card of items.
final class ReportCard {
  const ReportCard(this.title, this.items);

  final String title;
  final List<ReportItem> items;
}

/// Monthly summary, Cash & staff or Occupancy & beds.
final class ReportSection {
  const ReportSection(this.title, this.cards);

  final String title;
  final List<ReportCard> cards;
}

/// The whole report.
final class ReportDocument {
  const ReportDocument({
    required this.lodgingName,
    required this.month,
    required this.generated,
    required this.sections,
    this.loadedNote,
  });

  final String lodgingName;

  /// "Monthly report".
  String get title => 'Monthly report';

  /// "December 2026 (to date)".
  final String month;

  /// "Generated Thu 31 Dec 2026, 21:05".
  final String generated;

  /// Offline: when the figures were loaded.
  final String? loadedNote;
  final List<ReportSection> sections;

  /// Every word in it, for the font check.
  Iterable<String> get texts sync* {
    yield lodgingName;
    yield title;
    yield month;
    yield generated;
    if (loadedNote case final note?) yield note;
    for (final s in sections) {
      yield s.title;
      for (final c in s.cards) {
        yield c.title;
        for (final i in c.items) {
          yield* i.texts;
        }
      }
    }
  }
}

/// "Generated Thu 31 Dec 2026, 21:05" (Nairobi time).
String generatedLine(DateTime utc) =>
    'Generated ${formatDayDate(utc)} ${toNairobi(utc).year}, '
    '${formatTime(utc)}';

/// A change line in words, as a screen reader hears it: "▲ 8% vs
/// November" → "Up 8% vs November" (paper has no coloured arrow).
String changeWords(String line) => switch (line) {
  _ when line.startsWith('▲ ') => 'Up ${line.substring(2)}',
  _ when line.startsWith('▼ ') => 'Down ${line.substring(2)}',
  _ => line,
};

/// "1 night", "3 nights".
String nightsLabel(int n) => '$n ${n == 1 ? 'night' : 'nights'}';

/// "Fri 23 Oct", from a Nairobi date at UTC midnight (noon keeps it on
/// that day).
String reportDay(DateTime date) =>
    formatDayDate(nairobiInstant(date.year, date.month, date.day, 12));

/// The chart in words (the screen reader's label and the PDF's line):
/// "Occupancy by day, Thu 1 Oct to Sat 24 Oct: highest 100% on Fri 23
/// Oct, lowest 0% on Thu 1 Oct; today 50%."
String occupancyWords(OccupancyBedsReport r) {
  final days = [
    for (final d in r.days)
      if (d.percent != null) d,
  ];
  if (days.isEmpty) return 'Occupancy by day: no beds to let.';
  var high = days.first;
  var low = days.first;
  for (final d in days) {
    if (d.percent! > high.percent!) high = d;
    if (d.percent! < low.percent!) low = d;
  }
  final today = days.where((d) => d.isToday).firstOrNull;
  return 'Occupancy by day, ${reportDay(r.days.first.date)} to '
      '${reportDay(r.days.last.date)}: highest ${high.percent}% on '
      '${reportDay(high.date)}, lowest ${low.percent}% on '
      '${reportDay(low.date)}'
      '${today == null ? '' : '; today ${today.percent}%'}.';
}

/// "Busiest: Friday · quietest: Monday", or "No nights let this month.".
String weekdaysLine(OccupancyBedsReport r) => switch ((r.busiest, r.quietest)) {
  (final busy?, final quiet?) =>
    'Busiest: ${weekdayName(busy)} · quietest: ${weekdayName(quiet)}',
  _ => 'No nights let this month.',
};

/// The owner's report for one month, as the Reports screen shows it at
/// [loadedAt], generated at [generatedAt]. [offline]: the figures are the
/// last ones loaded, and the document says when.
ReportDocument reportDocument({
  required String lodgingName,
  required MonthlySummary summary,
  required CashStaffReport cashStaff,
  required OccupancyBedsReport occupancy,
  required DateTime loadedAt,
  required DateTime generatedAt,
  bool offline = false,
}) => ReportDocument(
  lodgingName: lodgingName,
  month: summary.month.label(loadedAt),
  generated: generatedLine(generatedAt),
  loadedNote: offline
      ? 'No internet: the figures as loaded '
            '${formatDayDateComma(loadedAt)}.'
      : null,
  sections: [
    ReportSection('Monthly summary', _summary(summary)),
    ReportSection('Cash & staff', _cashStaff(cashStaff)),
    ReportSection('Occupancy & beds', _occupancy(occupancy)),
  ],
);

String _withAmount(int count, int amount) =>
    count == 0 ? '0' : '$count · ${formatKes(amount)}';

List<ReportCard> _summary(MonthlySummary s) {
  final takings = s.money.takings;
  String share(String name, int? percent) =>
      percent == null ? name : '$name · $percent%';
  final n = s.counts;
  return [
    ReportCard('Net revenue · ${s.month.name}', [
      ReportLine(
        'Net revenue',
        formatKes(s.net),
        detail: changeWords(s.netLine),
        strong: true,
      ),
      ReportLine('Received', formatKes(s.money.received)),
      ReportLine('Refunds paid', formatKes(-s.money.refundsPaid)),
      if (s.money.voided > 0)
        ReportNote('${formatKes(s.money.voided)} voided, not counted.'),
    ]),
    ReportCard('Cash vs M-Pesa', [
      ReportLine(share('Cash', s.cashPercent), formatKes(takings.cash)),
      ReportLine(share('M-Pesa', s.mpesaPercent), formatKes(takings.mpesa)),
    ]),
    ReportCard('Occupancy', [
      ReportLine(
        'Occupancy',
        switch (s.occupancy) {
          final p? => '$p%',
          null => 'No beds',
        },
        detail:
            '${s.bedNightsLet} of ${s.bedNightsAvailable} '
            '${s.bedNightsAvailable == 1 ? 'bed-night' : 'bed-nights'} let'
            ' · ${changeWords(s.occupancyLine)}',
      ),
    ]),
    ReportCard('By category', [
      if (s.categories.isEmpty) const ReportNote('No nights let this month.'),
      for (final r in s.categories)
        ReportLine(
          r.name,
          formatKes(r.value),
          detail:
              '${nightsLabel(r.nights)} · avg ${formatKes(r.averagePrice)} '
              'a night',
        ),
    ]),
    ReportCard('Counts', [
      ReportLine('Check-ins', '${n.checkIns}'),
      ReportLine('Beds let', '${n.bedsLet}'),
      ReportLine('Extensions', '${n.extensions}'),
      ReportLine('Refunds paid', _withAmount(n.refunds, n.refundsAmount)),
      ReportLine('Voids', _withAmount(n.voids, n.voidsAmount)),
      ReportLine('Overstays', '${n.overstays}'),
    ]),
  ];
}

List<ReportCard> _cashStaff(CashStaffReport r) {
  final d = r.drawer;
  return [
    ReportCard('Staff', [
      if (r.people.isEmpty) const ReportNote('No shifts this month.'),
      for (final p in r.people) ...[
        ReportLine(p.name, '', detail: p.summaryLine, strong: true),
        ..._shiftFigures(p),
        ReportLine('Voids made', '${p.voids}', indent: true),
        ReportLine(
          'Refunds requested',
          p.refundsRequested == 0
              ? '0'
              : '${p.refundsRequested} · '
                    '${formatKes(p.refundsRequestedAmount)}',
          indent: true,
        ),
        if (p.shifts.isEmpty)
          const ReportLine(StaffPerson.noShifts, '', indent: true),
        for (final s in p.shifts)
          ReportLine(
            formatDayDateTime(s.openedAt),
            s.resultLine,
            detail: switch ((s.expected, s.counted)) {
              (final e?, final n?) =>
                'Expected ${formatKes(e)} · counted ${formatKes(n)}',
              _ => null,
            },
            indent: true,
          ),
      ],
    ]),
    ReportCard('Drawer', [
      ReportLine(
        'Checks',
        d.checks == 0 ? '0' : '${d.checks} · ${d.checksMatched} matched',
      ),
      if (d.collections.isEmpty)
        const ReportLine('Collections', 'None')
      else ...[
        const ReportSubheading('Collections'),
        for (final c in d.collections)
          ReportLine(
            formatDayDateTime(c.at),
            'taken ${formatKes(c.taken)} · left ${formatKes(c.left)}',
          ),
      ],
      if (d.start case final start?)
        ReportLine(
          'Starting cash',
          formatKes(start.counted),
          detail: 'Counted ${formatDayDate(start.at)}',
        ),
    ]),
  ];
}

List<ReportCard> _occupancy(OccupancyBedsReport r) => [
  ReportCard('Occupancy by day', [
    if (r.days.isNotEmpty)
      ReportBars(
        [
          for (final d in r.days)
            (day: reportDay(d.date), percent: d.percent, today: d.isToday),
        ],
        first: reportDay(r.days.first.date),
        last: r.days.last.isToday ? 'Today' : reportDay(r.days.last.date),
      ),
    ReportNote(occupancyWords(r)),
    ReportNote(weekdaysLine(r)),
  ]),
  ReportCard('Occupancy by category', [
    if (r.categories.isEmpty) const ReportNote('No beds.'),
    for (final c in r.categories)
      ReportLine(c.name, switch (c.percent) {
        final p? => '$p%',
        null => '—',
      }, detail: nightsLabel(c.nights)),
  ]),
  ReportCard('Stays', [
    ReportLine('Checked in', '${r.stays}'),
    ReportLine('Average length', averageNightsLine(r.averageNights)),
  ]),
  ReportCard('Overstays', [
    ReportLine('Stays', '${r.overstays}'),
    ReportLine('Total', r.overstays == 0 ? '—' : hoursLine(r.overstayTotal)),
    ReportLine('Longest', switch (r.longestOverstay) {
      final d? => hoursLine(d),
      null => '—',
    }, detail: r.longestOverstayBed),
  ]),
  ReportCard('Beds', [
    if (r.mostLet.isEmpty) const ReportNote('No beds.'),
    if (r.mostLet.isNotEmpty) ...[
      const ReportSubheading('Most let'),
      for (final b in r.mostLet) ReportLine(b.bed.name, nightsLabel(b.nights)),
    ],
    if (r.leastLet.isNotEmpty) ...[
      const ReportSubheading('Least let'),
      for (final b in r.leastLet) ReportLine(b.bed.name, nightsLabel(b.nights)),
    ],
  ]),
];

/// A person's shift figures; none for someone who only voided or asked
/// for refunds (a "No shifts" line follows their voids and requests).
List<ReportLine> _shiftFigures(StaffPerson p) => p.shifts.isEmpty
    ? const []
    : [
        ReportLine('Matched first time', '${p.matchedFirstTime}', indent: true),
        ReportLine('Matched on recount', '${p.matchedOnRecount}', indent: true),
        ReportLine(
          'Needed review',
          '${p.neededReview}',
          detail: p.neededReview == 0 ? null : p.reviewsLine,
          indent: true,
        ),
        ReportLine('Total short', formatKes(p.short), indent: true),
        ReportLine('Total over', formatKes(p.over), indent: true),
      ];
