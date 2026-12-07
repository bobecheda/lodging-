import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../core/money/kes.dart';
import '../../dashboard/presentation/today_cards.dart';
import '../domain/monthly_summary.dart';

/// The Monthly summary (PR 10a, brief "Owner reports (PR 10)"): net revenue
/// (the hero) with what made it, cash against M-Pesa, occupancy, the
/// categories and the month's counts. Every chart also says its figures in
/// words.
class MonthlySummaryCards extends StatelessWidget {
  const MonthlySummaryCards(this.summary, {super.key});

  final MonthlySummary summary;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: Space.x12);
    return Column(
      key: const ValueKey('report.summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NetCard(summary),
        gap,
        _SplitCard(summary),
        gap,
        _OccupancyCard(summary),
        gap,
        _CategoriesCard(summary),
        gap,
        _CountsCard(summary.counts),
      ],
    );
  }
}

// A label on the left, a figure on the right (every report card).
class ReportFigureRow extends StatelessWidget {
  const ReportFigureRow(
    this.label,
    this.figure, {
    required this.figureKey,
    this.detail,
    this.onHero = false,
    super.key,
  });

  final String label;
  final String figure;
  final String figureKey;

  /// Words under the label ("0 approved · 0 rejected · 1 waiting"), so
  /// the figure stays a short number; keyed `<figureKey>.detail`.
  final String? detail;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x4),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: t.body.copyWith(
                      color: onHero ? c.marineTint : c.inkSoft,
                    ),
                  ),
                  if (detail case final detail?)
                    Text(
                      detail,
                      key: ValueKey('$figureKey.detail'),
                      style: t.secondary.copyWith(
                        color: onHero ? c.marineTint : c.muted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Space.x12),
            // A long figure ("0 approved · 0 rejected · 1 waiting") wraps,
            // right-aligned, in at most half the row; a short one keeps
            // the right edge.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
              child: Text(
                figure,
                key: ValueKey(figureKey),
                textAlign: TextAlign.end,
                style: onHero
                    ? t.moneySmall.copyWith(color: c.white)
                    : t.moneySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Marine, the screen's one hero: the month's net, against the month
/// before, then what came in and went out.
class _NetCard extends StatelessWidget {
  const _NetCard(this.s);

  final MonthlySummary s;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Container(
      key: const ValueKey('report.netCard'),
      padding: const EdgeInsets.all(Space.x20),
      decoration: BoxDecoration(
        color: c.marine,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Net revenue · ${s.month.name}',
              style: t.secondary.copyWith(color: c.marineTint),
            ),
          ),
          const SizedBox(height: Space.x8),
          Text(
            formatKes(s.net),
            key: const ValueKey('report.net'),
            style: t.moneyHero.copyWith(color: c.white),
          ),
          const SizedBox(height: Space.x6),
          ChangeLine(s.netLine, keyName: 'report.net.vs', onHero: true),
          const SizedBox(height: Space.x12),
          ReportFigureRow(
            'Received',
            formatKes(s.money.received),
            figureKey: 'report.received',
            onHero: true,
          ),
          ReportFigureRow(
            'Refunds paid',
            formatKes(-s.money.refundsPaid),
            figureKey: 'report.refundsPaid',
            onHero: true,
          ),
          if (s.money.voided > 0) ...[
            const SizedBox(height: Space.x4),
            Text(
              '${formatKes(s.money.voided)} voided, not counted.',
              key: const ValueKey('report.voided'),
              style: t.secondary.copyWith(color: c.marineTint),
            ),
          ],
        ],
      ),
    );
  }
}

class _SplitCard extends StatelessWidget {
  const _SplitCard(this.s);

  final MonthlySummary s;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final takings = s.money.takings;
    String share(String name, int? percent) =>
        percent == null ? name : '$name · $percent%';
    return TodayCard(
      key: const ValueKey('report.split'),
      title: 'Cash vs M-Pesa',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentBar([
            (takings.cash, c.marineTint, c.marine),
            (takings.mpesa, c.marine, null),
          ], height: Space.x10),
          const SizedBox(height: Space.x8),
          ReportFigureRow(
            share('Cash', s.cashPercent),
            formatKes(takings.cash),
            figureKey: 'report.cash',
          ),
          ReportFigureRow(
            share('M-Pesa', s.mpesaPercent),
            formatKes(takings.mpesa),
            figureKey: 'report.mpesa',
          ),
        ],
      ),
    );
  }
}

class _OccupancyCard extends StatelessWidget {
  const _OccupancyCard(this.s);

  final MonthlySummary s;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final nights = s.bedNightsAvailable == 1 ? 'bed-night' : 'bed-nights';
    return TodayCard(
      key: const ValueKey('report.occupancyCard'),
      title: 'Occupancy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            switch (s.occupancy) {
              final p? => '$p%',
              null => 'No beds',
            },
            key: const ValueKey('report.occupancy'),
            style: t.moneyHero,
          ),
          const SizedBox(height: Space.x4),
          Text(
            '${s.bedNightsLet} of ${s.bedNightsAvailable} $nights let',
            key: const ValueKey('report.bedNights'),
            style: t.body.copyWith(color: c.inkSoft),
          ),
          const SizedBox(height: Space.x6),
          ChangeLine(s.occupancyLine, keyName: 'report.occupancy.vs'),
        ],
      ),
    );
  }
}

class _CategoriesCard extends StatelessWidget {
  const _CategoriesCard(this.s);

  final MonthlySummary s;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return TodayCard(
      key: const ValueKey('report.categories'),
      title: 'By category',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.categories.isEmpty)
            Text(
              'No nights let this month.',
              style: t.body.copyWith(color: c.inkSoft),
            ),
          for (final r in s.categories)
            Padding(
              key: ValueKey('report.category.${r.name}'),
              padding: const EdgeInsets.symmetric(vertical: Space.x6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name, style: t.bodyMedium),
                        Text(
                          '${r.nights} ${r.nights == 1 ? 'night' : 'nights'}'
                          ' · avg ${formatKes(r.averagePrice)} a night',
                          key: ValueKey('report.category.${r.name}.nights'),
                          style: t.secondary.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.x12),
                  Text(
                    formatKes(r.value),
                    key: ValueKey('report.category.${r.name}.value'),
                    style: t.moneySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CountsCard extends StatelessWidget {
  const _CountsCard(this.n);

  final ReportCounts n;

  @override
  Widget build(BuildContext context) {
    String withAmount(int count, int amount) =>
        count == 0 ? '0' : '$count · ${formatKes(amount)}';
    return TodayCard(
      key: const ValueKey('report.counts'),
      title: 'Counts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportFigureRow(
            'Check-ins',
            '${n.checkIns}',
            figureKey: 'report.checkIns',
          ),
          ReportFigureRow(
            'Beds let',
            '${n.bedsLet}',
            figureKey: 'report.bedsLet',
          ),
          ReportFigureRow(
            'Extensions',
            '${n.extensions}',
            figureKey: 'report.extensions',
          ),
          ReportFigureRow(
            'Refunds paid',
            withAmount(n.refunds, n.refundsAmount),
            figureKey: 'report.refunds',
          ),
          ReportFigureRow(
            'Voids',
            withAmount(n.voids, n.voidsAmount),
            figureKey: 'report.voids',
          ),
          ReportFigureRow(
            'Overstays',
            '${n.overstays}',
            figureKey: 'report.overstays',
          ),
        ],
      ),
    );
  }
}
