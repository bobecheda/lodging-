import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../dashboard/presentation/today_cards.dart';
import '../domain/cash_staff.dart';
import 'summary_cards.dart';

/// Cash & staff (PR 10b, brief "Owner reports (PR 10)"): one line a person
/// who worked a shift, most problems first, each opening to their counts
/// and shifts; then the drawer's checks, collections and starting cash.
class CashStaffCards extends StatelessWidget {
  const CashStaffCards(this.report, {super.key});

  final CashStaffReport report;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('report.cashStaff'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _StaffCard(report.people),
      const SizedBox(height: Space.x12),
      _DrawerCard(report.drawer),
    ],
  );
}

class _StaffCard extends StatefulWidget {
  const _StaffCard(this.people);

  final List<StaffPerson> people;

  @override
  State<_StaffCard> createState() => _StaffCardState();
}

class _StaffCardState extends State<_StaffCard> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return TodayCard(
      key: const ValueKey('report.staff'),
      title: 'Staff',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.people.isEmpty)
            Text(
              'No shifts this month.',
              style: t.body.copyWith(color: c.inkSoft),
            ),
          for (final (i, p) in widget.people.indexed) ...[
            if (i > 0) Divider(height: Space.x16, color: c.lineSoft),
            _PersonRow(
              p,
              open: _open.contains(p.id),
              onTap: () => setState(
                () =>
                    _open.contains(p.id) ? _open.remove(p.id) : _open.add(p.id),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(this.p, {required this.open, required this.onTap});

  final StaffPerson p;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final key = 'report.person.${p.id}';
    // Someone who only voided or asked for refunds: no shift figures, only
    // their voids, their requests and one "No shifts" line.
    final none = p.shifts.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: '${p.name}. ${p.summaryLine}',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey(key),
            onTap: onTap,
            borderRadius: BorderRadius.circular(Radii.card),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.target),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: t.bodyMedium),
                          Text(
                            p.summaryLine,
                            key: ValueKey('$key.summary'),
                            style: t.secondary.copyWith(
                              color: p.flagged ? c.redText : c.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.x8),
                    Icon(
                      open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 18,
                      color: c.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (open)
          Padding(
            key: ValueKey('$key.open'),
            padding: const EdgeInsets.only(top: Space.x4, bottom: Space.x8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!none) ...[
                  ReportFigureRow(
                    'Matched first time',
                    '${p.matchedFirstTime}',
                    figureKey: '$key.firstTime',
                  ),
                  ReportFigureRow(
                    'Matched on recount',
                    '${p.matchedOnRecount}',
                    figureKey: '$key.recount',
                  ),
                  ReportFigureRow(
                    'Needed review',
                    '${p.neededReview}',
                    detail: p.neededReview == 0 ? null : p.reviewsLine,
                    figureKey: '$key.reviews',
                  ),
                  ReportFigureRow(
                    'Total short',
                    formatKes(p.short),
                    figureKey: '$key.short',
                  ),
                  ReportFigureRow(
                    'Total over',
                    formatKes(p.over),
                    figureKey: '$key.over',
                  ),
                ],
                ReportFigureRow(
                  'Voids made',
                  '${p.voids}',
                  figureKey: '$key.voids',
                ),
                ReportFigureRow(
                  'Refunds requested',
                  p.refundsRequested == 0
                      ? '0'
                      : '${p.refundsRequested} · '
                            '${formatKes(p.refundsRequestedAmount)}',
                  figureKey: '$key.refunds',
                ),
                const SizedBox(height: Space.x8),
                if (none)
                  Text(
                    StaffPerson.noShifts,
                    key: ValueKey('$key.noShifts'),
                    style: t.body.copyWith(color: c.inkSoft),
                  )
                else ...[
                  Text(
                    'Shifts',
                    style: t.secondaryMedium.copyWith(color: c.inkSoft),
                  ),
                  for (final s in p.shifts)
                    _ShiftLine(s, keyName: '$key.shift'),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// One shift: its date, expected and counted, and how it ended.
class _ShiftLine extends StatelessWidget {
  const _ShiftLine(this.s, {required this.keyName});

  final StaffShift s;
  final String keyName;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final key = '$keyName.${s.shiftId}';
    final bad = switch (s.result) {
      ShiftResult.rejected || ShiftResult.waiting => true,
      _ => false,
    };
    return Padding(
      key: ValueKey(key),
      padding: const EdgeInsets.symmetric(vertical: Space.x6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatDayDateTime(s.openedAt), style: t.body),
          if ((s.expected, s.counted) case (final e?, final n?))
            Text(
              'Expected ${formatKes(e)} · counted ${formatKes(n)}',
              key: ValueKey('$key.figures'),
              style: t.secondary.copyWith(color: c.inkSoft),
            ),
          Text(
            s.resultLine,
            key: ValueKey('$key.result'),
            style: t.secondaryMedium.copyWith(
              color: bad ? c.redText : c.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerCard extends StatelessWidget {
  const _DrawerCard(this.d);

  final DrawerMonth d;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return TodayCard(
      key: const ValueKey('report.drawer'),
      title: 'Drawer',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportFigureRow(
            'Checks',
            d.checks == 0 ? '0' : '${d.checks} · ${d.checksMatched} matched',
            figureKey: 'report.drawer.checks',
          ),
          if (d.collections.isEmpty)
            const ReportFigureRow(
              'Collections',
              'None',
              figureKey: 'report.drawer.collections',
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(top: Space.x4),
              child: Text(
                'Collections',
                style: t.body.copyWith(color: c.inkSoft),
              ),
            ),
            for (final (i, line) in d.collections.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x4),
                child: Text(
                  '${formatDayDateTime(line.at)} · taken '
                  '${formatKes(line.taken)} · left ${formatKes(line.left)}',
                  key: ValueKey('report.drawer.collection.$i'),
                  style: t.secondary,
                ),
              ),
          ],
          if (d.start case final start?)
            ReportFigureRow(
              'Starting cash',
              formatKes(start.counted),
              detail: 'Counted ${formatDayDate(start.at)}',
              figureKey: 'report.drawer.start',
            ),
        ],
      ),
    );
  }
}
