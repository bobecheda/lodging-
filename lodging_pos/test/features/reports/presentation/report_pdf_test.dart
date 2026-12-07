import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/theme/receipt_print_style.dart';
import 'package:lodging_pos/app/theme/report_print_style.dart';
import 'package:lodging_pos/features/reports/domain/report_document.dart';
import 'package:lodging_pos/features/reports/presentation/report_pdf.dart';
import 'package:pdf/pdf.dart';

/// The report's PDF (PR 10c): A4, the receipt's fonts, every character it
/// uses drawable in them, long reports over several pages.
void main() {
  ReportDocument doc({int people = 1, String month = 'October 2026'}) =>
      ReportDocument(
        lodgingName: 'UB40',
        month: month,
        generated: 'Generated Sat 24 Oct 2026, 09:41',
        loadedNote: 'No internet: the figures as loaded Sat 24 Oct, 09:30.',
        sections: [
          ReportSection('Monthly summary', [
            const ReportCard('Net revenue · October 2026', [
              ReportLine(
                'Net revenue',
                'KES 4,200',
                detail: 'Up 8% vs September',
                strong: true,
              ),
              ReportLine('Refunds paid', '−KES 1,400'),
              ReportNote('KES 700 voided, not counted.'),
            ]),
          ]),
          ReportSection('Cash & staff', [
            ReportCard('Staff', [
              for (var i = 0; i < people; i++) ...[
                ReportLine(
                  'Person $i',
                  '',
                  detail: '6 shifts · 3 needed review · short KES 400',
                  strong: true,
                ),
                const ReportLine(
                  'Thu 22 Oct · 23:30',
                  'Short KES 300 · waiting for review',
                  detail: 'Expected KES 3,000 · counted KES 2,700',
                  indent: true,
                ),
              ],
            ]),
          ]),
          ReportSection('Occupancy & beds', [
            ReportCard('Occupancy by day', [
              ReportBars(
                [
                  for (var d = 1; d <= 24; d++)
                    (day: '$d Oct', percent: d * 4, today: d == 24),
                ],
                first: 'Thu 1 Oct',
                last: 'Today',
              ),
              const ReportNote('Busiest: Friday · quietest: Monday'),
            ]),
            const ReportCard('Overstays', [
              ReportLine('Total', '—'),
              ReportLine('Longest', '3 h', detail: 'Room 1 · Bed A'),
            ]),
          ]),
        ],
      );

  testWidgets('an A4 PDF; its file is named for the lodging and the '
      'month', (tester) async {
    expect(reportPageFormat, PdfPageFormat.a4);
    final fonts = await tester.runAsync(() => ReceiptFonts.load(rootBundle));
    final pdf = await tester.runAsync(() => buildReportPdf(doc(), fonts!));
    expect(ascii.decode(pdf!.sublist(0, 5)), '%PDF-');
    expect(
      reportFileName(doc(month: 'December 2026 (to date)')),
      'UB40 report December 2026.pdf',
    );
    expect(
      reportFileName(
        ReportDocument(
          lodgingName: 'A/B: Inn',
          month: 'October 2026',
          generated: '',
          sections: const [],
        ),
      ),
      'AB Inn report October 2026.pdf',
    );
  });

  testWidgets('a long report runs over several pages instead of failing', (
    tester,
  ) async {
    final fonts = await tester.runAsync(() => ReceiptFonts.load(rootBundle));
    final one = await tester.runAsync(() => buildReportPdf(doc(), fonts!));
    final many = await tester.runAsync(
      () => buildReportPdf(doc(people: 60), fonts!),
    );
    int pages(List<int> pdf) =>
        RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(pdf)).length;
    expect(pages(one!), 1);
    expect(pages(many!), greaterThan(2));
  });

  testWidgets('every character a report uses is in the receipt’s fonts '
      '(no missing-glyph boxes on paper)', (tester) async {
    Future<Set<int>> runes(String asset) async {
      final data = await tester.runAsync(() => rootBundle.load(asset));
      return TtfParser(data!).charToGlyphIndexMap.keys.toSet();
    }

    final body = await runes('assets/fonts/manrope/manrope-medium.ttf');
    final strong = await runes('assets/fonts/manrope/manrope-bold.ttf');
    final mono = await runes(
      'assets/fonts/ibm_plex_mono/IBMPlexMono-SemiBold.ttf',
    );
    // What reports write: the screen's words and figures, and the
    // separators and signs they use.
    final words = [
      ...doc().texts,
      'Occupancy by day, Thu 1 Oct to Sat 24 Oct: highest 100% on Fri 23 '
          'Oct, lowest 0% on Thu 1 Oct; today 50%.',
      '0 approved · 0 rejected · 1 waiting',
      '2.5 nights',
      '4 h 30 min',
      'Down 5 pts vs September',
      'Same vs September',
      'Nothing taken in September to compare',
      'Counted Thu 22 Oct',
    ];
    for (final w in words) {
      for (final r in w.runes) {
        if (r == 0x20) continue;
        final c = String.fromCharCode(r);
        expect(body, contains(r), reason: '"$c" in "$w" (Manrope)');
        expect(strong, contains(r), reason: '"$c" in "$w" (Manrope Bold)');
        expect(mono, contains(r), reason: '"$c" in "$w" (IBM Plex Mono)');
      }
    }
  });
}
