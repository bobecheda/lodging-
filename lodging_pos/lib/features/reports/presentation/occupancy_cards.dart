import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../core/clock/nairobi.dart';
import '../../dashboard/presentation/today_cards.dart';
import '../domain/occupancy_beds.dart';
import 'summary_cards.dart';

/// Occupancy & beds (PR 10b, brief "Owner reports (PR 10)"): a bar a day
/// (today solid), the busiest and quietest weekday, each category, the
/// stays, the overstays and the beds let most and least. The chart also
/// says its figures in words.
class OccupancyCards extends StatelessWidget {
  const OccupancyCards(this.report, {super.key});

  final OccupancyBedsReport report;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: Space.x12);
    return Column(
      key: const ValueKey('report.occupancyBeds'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DaysCard(report),
        gap,
        _CategoriesCard(report.categories),
        gap,
        _StaysCard(report),
        gap,
        _OverstaysCard(report),
        gap,
        _BedsCard(report),
      ],
    );
  }
}

String _nights(int n) => '$n ${n == 1 ? 'night' : 'nights'}';

/// `2026-10-24`, for keys.
String _code(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// The bar's date as the desk writes dates ("Fri 23 Oct"); [date] is a
/// Nairobi date at UTC midnight, so noon keeps it on that day.
String _day(DateTime date) =>
    formatDayDate(nairobiInstant(date.year, date.month, date.day, 12));

class _DaysCard extends StatelessWidget {
  const _DaysCard(this.r);

  final OccupancyBedsReport r;

  /// "Occupancy by day, 1 Oct to 24 Oct: highest 100% on Fri 23 Oct,
  /// lowest 0% on Thu 1 Oct; today 50%."
  String get _words {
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
    return 'Occupancy by day, ${_day(r.days.first.date)} to '
        '${_day(r.days.last.date)}: highest ${high.percent}% on '
        '${_day(high.date)}, lowest ${low.percent}% on ${_day(low.date)}'
        '${today == null ? '' : '; today ${today.percent}%'}.';
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    const chartHeight = 80.0;
    return TodayCard(
      key: const ValueKey('report.days'),
      title: 'Occupancy by day',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: _words,
            excludeSemantics: true,
            child: SizedBox(
              height: chartHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, d) in r.days.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      child: Container(
                        key: ValueKey(
                          'report.day.${_code(d.date)}'
                          '${d.isToday ? '.today' : ''}',
                        ),
                        height: switch (d.percent) {
                          null || 0 => 2,
                          final p => (chartHeight * p / 100).clamp(
                            3.0,
                            chartHeight,
                          ),
                        },
                        decoration: BoxDecoration(
                          color: d.isToday ? c.marine : c.marineTintStrong,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.x6),
          ExcludeSemantics(
            child: Row(
              children: [
                Text(_day(r.days.first.date), style: t.meta),
                const Spacer(),
                Text(
                  r.days.last.isToday ? 'Today' : _day(r.days.last.date),
                  style: t.meta,
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x10),
          Text(
            switch ((r.busiest, r.quietest)) {
              (final busy?, final quiet?) =>
                'Busiest: ${weekdayName(busy)} · quietest: '
                    '${weekdayName(quiet)}',
              _ => 'No nights let this month.',
            },
            key: const ValueKey('report.weekdays'),
            style: t.body.copyWith(color: c.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _CategoriesCard extends StatelessWidget {
  const _CategoriesCard(this.categories);

  final List<CategoryOccupancy> categories;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return TodayCard(
      key: const ValueKey('report.occ.categories'),
      title: 'Occupancy by category',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (categories.isEmpty)
            Text('No beds.', style: t.body.copyWith(color: c.inkSoft)),
          for (final cat in categories)
            Padding(
              key: ValueKey('report.occ.category.${cat.name}'),
              padding: const EdgeInsets.symmetric(vertical: Space.x4),
              child: Row(
                children: [
                  Expanded(child: Text(cat.name, style: t.bodyMedium)),
                  Text(
                    _nights(cat.nights),
                    style: t.body.copyWith(color: c.inkSoft),
                  ),
                  const SizedBox(width: Space.x12),
                  Text(switch (cat.percent) {
                    final p? => '$p%',
                    null => '—',
                  }, style: t.moneySmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StaysCard extends StatelessWidget {
  const _StaysCard(this.r);

  final OccupancyBedsReport r;

  @override
  Widget build(BuildContext context) => TodayCard(
    key: const ValueKey('report.stays'),
    title: 'Stays',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportFigureRow(
          'Checked in',
          '${r.stays}',
          figureKey: 'report.stays.count',
        ),
        ReportFigureRow(
          'Average length',
          averageNightsLine(r.averageNights),
          figureKey: 'report.stays.average',
        ),
      ],
    ),
  );
}

class _OverstaysCard extends StatelessWidget {
  const _OverstaysCard(this.r);

  final OccupancyBedsReport r;

  @override
  Widget build(BuildContext context) => TodayCard(
    key: const ValueKey('report.overstaysCard'),
    title: 'Overstays',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportFigureRow(
          'Stays',
          '${r.overstays}',
          figureKey: 'report.overstays.count',
        ),
        ReportFigureRow(
          'Total',
          r.overstays == 0 ? '—' : hoursLine(r.overstayTotal),
          figureKey: 'report.overstays.total',
        ),
        ReportFigureRow('Longest', switch ((
          r.longestOverstay,
          r.longestOverstayBed,
        )) {
          (final d?, final bed?) => '${hoursLine(d)} · $bed',
          (final d?, null) => hoursLine(d),
          _ => '—',
        }, figureKey: 'report.overstays.longest'),
      ],
    ),
  );
}

class _BedsCard extends StatelessWidget {
  const _BedsCard(this.r);

  final OccupancyBedsReport r;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    Widget heading(String text, String key) => Padding(
      padding: const EdgeInsets.only(top: Space.x4, bottom: Space.x4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          key: ValueKey(key),
          style: t.secondaryMedium.copyWith(color: c.inkSoft),
        ),
      ),
    );
    Widget bed(BedNightsLet b) => Padding(
      key: ValueKey('report.bed.${b.bed.id}'),
      padding: const EdgeInsets.symmetric(vertical: Space.x4),
      child: Row(
        children: [
          Expanded(child: Text(b.bed.name, style: t.body)),
          const SizedBox(width: Space.x12),
          Text(
            _nights(b.nights),
            style: t.body.copyWith(
              color: b.nights == 0 ? c.redText : c.inkSoft,
            ),
          ),
        ],
      ),
    );
    return TodayCard(
      key: const ValueKey('report.beds'),
      title: 'Beds',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r.mostLet.isEmpty)
            Text('No beds.', style: t.body.copyWith(color: c.inkSoft)),
          if (r.mostLet.isNotEmpty) ...[
            heading('Most let', 'report.beds.most'),
            for (final b in r.mostLet) bed(b),
          ],
          if (r.leastLet.isNotEmpty) ...[
            const SizedBox(height: Space.x8),
            heading('Least let', 'report.beds.least'),
            for (final b in r.leastLet) bed(b),
          ],
        ],
      ),
    );
  }
}
