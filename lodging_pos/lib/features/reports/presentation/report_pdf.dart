import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../app/theme/receipt_print_style.dart';
import '../../../app/theme/report_print_style.dart';
import '../domain/report_document.dart';

/// The file's name: "UB40 report October 2026.pdf".
String reportFileName(ReportDocument doc) {
  final name = doc.lodgingName.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
  final month = doc.month.replaceAll(' (to date)', '');
  return '${name.isEmpty ? 'Lodging' : name} report $month.pdf';
}

/// [doc] as an A4 PDF in the receipt's fonts: the receipt's wordmark, the
/// title, month and "Generated …" line, then the three reports as cards,
/// a page number at the foot. Black and greys, so it prints anywhere.
Future<Uint8List> buildReportPdf(ReportDocument doc, ReceiptFonts fonts) {
  final st = ReportPrintStyle(fonts);
  const ink = ReportPrintStyle.ink;

  pw.Widget lineOf(ReportLine l) => pw.Padding(
    padding: pw.EdgeInsets.only(left: l.indent ? 12 : 0, top: 2, bottom: 2),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(l.label, style: l.strong ? st.strongLabel : st.label),
              if (l.detail case final d?) pw.Text(d, style: st.detail),
            ],
          ),
        ),
        if (l.value.isNotEmpty) ...[
          pw.SizedBox(width: 12),
          pw.ConstrainedBox(
            constraints: const pw.BoxConstraints(maxWidth: 220),
            child: pw.Text(
              l.value,
              textAlign: pw.TextAlign.right,
              style: l.strong ? st.strongValue : st.value,
            ),
          ),
        ],
      ],
    ),
  );

  pw.Widget bars(ReportBars b) {
    const height = ReportPrintStyle.barsHeight;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(
          height: height,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              for (final (i, d) in b.days.indexed) ...[
                if (i > 0) pw.SizedBox(width: 2),
                pw.Expanded(
                  child: pw.Container(
                    height: switch (d.percent) {
                      null || 0 => 1.5,
                      final p => (height * p / 100).clamp(2.0, height),
                    },
                    color: d.today ? ink : ReportPrintStyle.barFill,
                  ),
                ),
              ],
            ],
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Row(
          children: [
            pw.Text(b.first, style: st.detail),
            pw.Spacer(),
            pw.Text(b.last, style: st.detail),
          ],
        ),
        pw.SizedBox(height: 4),
      ],
    );
  }

  pw.Widget item(ReportItem i) => switch (i) {
    ReportLine() => lineOf(i),
    ReportSubheading(:final text) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 4, bottom: 2),
      child: pw.Text(text, style: st.subheading),
    ),
    ReportNote(:final text) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Text(text, style: st.label),
    ),
    ReportBars() => bars(i),
  };

  // A card is its title over a rule, then its items one by one, so a long
  // one (many people) breaks between lines onto the next page. The title
  // (and a section's title, [above]) stays with the card's first item, so
  // no title is left alone at the foot of a page.
  List<pw.Widget> card(ReportCard c, {pw.Widget? above}) {
    final title = pw.Container(
      margin: const pw.EdgeInsets.only(top: 6, bottom: 4),
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(
            color: ReportPrintStyle.line,
            width: ReportPrintStyle.hairline,
          ),
        ),
      ),
      child: pw.Text(c.title, style: st.cardTitle),
    );
    return [
      // A Column alone would split across pages; Inseparable keeps it whole.
      pw.Inseparable(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            ?above,
            title,
            if (c.items.isNotEmpty) item(c.items.first),
          ],
        ),
      ),
      for (final i in c.items.skip(1)) item(i),
      pw.SizedBox(height: 6),
    ];
  }

  final pdf = pw.Document(
    title: '${doc.lodgingName} · ${doc.title} · ${doc.month}',
    author: doc.lodgingName,
  );
  pdf.addPage(
    pw.MultiPage(
      pageFormat: reportPageFormat.copyWith(
        marginLeft: ReportPrintStyle.marginSide,
        marginRight: ReportPrintStyle.marginSide,
        marginTop: ReportPrintStyle.marginEnd,
        marginBottom: ReportPrintStyle.marginEnd,
      ),
      header: (context) => context.pageNumber == 1
          ? pw.SizedBox()
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Text(
                '${doc.lodgingName} · ${doc.title} · ${doc.month}',
                style: st.detail,
              ),
            ),
      footer: (context) => pw.Row(
        children: [
          pw.Text(doc.generated, style: st.detail),
          pw.Spacer(),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: st.detail,
          ),
        ],
      ),
      build: (context) => [
        // The receipt's wordmark, then the title and month on the right.
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(doc.lodgingName, style: st.brandName),
                pw.Text('LODGING', style: st.brandWord),
              ],
            ),
            pw.Spacer(),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(doc.title, style: st.title),
                pw.Text(doc.month, style: st.month),
                pw.Text(doc.generated, style: st.detail),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(height: ReportPrintStyle.rule, color: ink),
        if (doc.loadedNote case final note?)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Text(note, style: st.notice),
          ),
        for (final s in doc.sections)
          for (final (i, c) in s.cards.indexed)
            ...card(
              c,
              above: i == 0
                  ? pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 16, bottom: 8),
                      child: pw.Text(s.title, style: st.section),
                    )
                  : null,
            ),
      ],
    ),
  );
  return pdf.save();
}
