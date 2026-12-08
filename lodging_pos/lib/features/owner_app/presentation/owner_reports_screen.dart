import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../reports/domain/report_document.dart';
import '../../reports/domain/report_month.dart';
import '../../reports/presentation/cash_staff_cards.dart';
import '../../reports/presentation/occupancy_cards.dart';
import '../../reports/presentation/report_pdf.dart';
import '../../reports/presentation/summary_cards.dart';
import 'owner_more_pages.dart';
import 'owner_providers.dart';
import 'owner_report_pdf.dart';
import 'owner_states.dart';

/// More → Reports (PR 10, brief "Owner reports (PR 10)"): a month picker
/// ("December 2026 (to date)" by default, back to the first month with
/// data), then the Monthly summary (10a), Cash & staff and Occupancy &
/// beds (10b), one under the other, and Download PDF (10c: A4, through
/// the share sheet). Worked out on the phone from the cloud's rows with
/// the rules Money and Today use (docs/reports.md). Pull down to reload.
class OwnerReportsScreen extends ConsumerStatefulWidget {
  const OwnerReportsScreen({super.key});

  @override
  ConsumerState<OwnerReportsScreen> createState() => _OwnerReportsState();
}

class _OwnerReportsState extends ConsumerState<OwnerReportsScreen> {
  /// Null: this month.
  ReportMonth? _month;

  /// The PDF is being made.
  var _pdfBusy = false;
  var _pdfFailed = false;

  /// The month shown as an A4 PDF, offered through the share sheet.
  Future<void> _downloadPdf(OwnerReportSnapshot snapshot) async {
    setState(() {
      _pdfBusy = true;
      _pdfFailed = false;
    });
    try {
      final name =
          ref.read(ownerTodayDataProvider).value?.today.lodgingName.trim() ??
          '';
      final doc = reportDocument(
        lodgingName: name.isEmpty ? 'Lodging' : name,
        summary: snapshot.summary,
        cashStaff: snapshot.cashStaff,
        occupancy: snapshot.occupancy,
        loadedAt: snapshot.loadedAt,
        generatedAt: ref.read(ownerClockProvider).now(),
        offline: snapshot.offline,
      );
      final pdf = await buildReportPdf(
        doc,
        await ref.read(reportFontsProvider.future),
      );
      await ref
          .read(reportPdfOutputProvider)
          .share(pdf, fileName: reportFileName(doc));
    } on Object {
      if (mounted) setState(() => _pdfFailed = true);
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(ownerClockProvider).now();
    final data = ownerReportDataProvider(_month);
    return ownerMorePageOf(
      ref.watch(data),
      what: 'Reports',
      keyPrefix: 'owner.reports',
      onRetry: () => ref.invalidate(data),
      data: (snapshot) {
        if (snapshot == null) return const SizedBox.shrink();
        return OwnerMorePage(
          title: 'Reports',
          listKey: 'owner.reports',
          onRefresh: () => ref.read(data.notifier).refresh(),
          children: [
            if (snapshot.offline) ...[
              OwnerOfflineNote(
                loadedAt: snapshot.loadedAt,
                now: now,
                textKey: 'owner.reports.offline',
              ),
              const SizedBox(height: Space.x16),
            ],
            _MonthPicker(
              months: snapshot.months,
              selected: snapshot.month,
              now: snapshot.loadedAt,
              onPick: (m) => setState(
                () => _month = m.isCurrent(snapshot.loadedAt) ? null : m,
              ),
            ),
            const SizedBox(height: Space.x12),
            AppButton.secondary(
              key: const ValueKey('reports.pdf'),
              label: 'Download PDF',
              icon: LucideIcons.fileDown,
              busy: _pdfBusy,
              onPressed: () => _downloadPdf(snapshot),
            ),
            if (_pdfFailed)
              Padding(
                padding: const EdgeInsets.only(top: Space.x8),
                child: Text(
                  'The PDF couldn’t be made. Try again.',
                  key: const ValueKey('reports.pdf.error'),
                  style: LodgingType.of(context).secondary
                      .copyWith(color: LodgingColors.of(context).redText),
                ),
              ),
            const _SectionTitle('Monthly summary'),
            MonthlySummaryCards(snapshot.summary),
            const _SectionTitle('Cash & staff'),
            CashStaffCards(snapshot.cashStaff),
            const _SectionTitle('Occupancy & beds'),
            OccupancyCards(snapshot.occupancy),
          ],
        );
      },
    );
  }
}

/// A report's title: Monthly summary, Cash & staff, Occupancy & beds.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.x24, bottom: Space.x12),
    child: Semantics(
      header: true,
      child: Text(title, style: LodgingType.of(context).sectionTitle),
    ),
  );
}

/// "December 2026 (to date)" ▾: opens the months to pick from.
class _MonthPicker extends StatelessWidget {
  const _MonthPicker({
    required this.months,
    required this.selected,
    required this.now,
    required this.onPick,
  });

  final List<ReportMonth> months;
  final ReportMonth selected;
  final DateTime now;
  final ValueChanged<ReportMonth> onPick;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<ReportMonth>(
      context: context,
      showDragHandle: true,
      builder: (sheet) {
        final c = LodgingColors.of(sheet);
        final t = LodgingType.of(sheet);
        return SafeArea(
          child: ListView(
            key: const ValueKey('reports.months'),
            shrinkWrap: true,
            children: [
              for (final m in months)
                ListTile(
                  key: ValueKey('reports.month.${m.code}'),
                  minTileHeight: Sizes.target + 4,
                  title: Text(m.label(now), style: t.body),
                  trailing: m == selected
                      ? Icon(LucideIcons.check, color: c.marine)
                      : null,
                  selected: m == selected,
                  onTap: () => Navigator.of(sheet).pop(m),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null && picked != selected) onPick(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return OwnerCardFrame(
      child: Semantics(
        button: true,
        label: 'Month: ${selected.label(now)}. Change month',
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey('reports.month'),
          onTap: () => _open(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.target + 4),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x16,
                vertical: Space.x10,
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.calendar, size: 20, color: c.marine),
                  const SizedBox(width: Space.x12),
                  Expanded(
                    child: Text(
                      selected.label(now),
                      key: const ValueKey('reports.month.label'),
                      style: t.bodyMedium,
                    ),
                  ),
                  Icon(LucideIcons.chevronDown, size: 18, color: c.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
