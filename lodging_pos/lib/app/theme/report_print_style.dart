import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'receipt_print_style.dart';

/// The owner's report on paper (PR 10c): A4, the receipt's fonts, black and
/// greys only so it prints anywhere; sizes in points.
const reportPageFormat = PdfPageFormat.a4;

final class ReportPrintStyle {
  ReportPrintStyle(this.fonts);

  final ReceiptFonts fonts;

  static const ink = PdfColors.black;
  static const soft = PdfColor.fromInt(0xFF3A4556);
  static const muted = PdfColor.fromInt(0xFF5B6577);
  static const line = PdfColor.fromInt(0xFFC9D5E6);
  static const barFill = PdfColor.fromInt(0xFFB4C3D8);

  static const marginSide = 40.0;
  static const marginEnd = 36.0;
  static const rule = 1.2;
  static const hairline = 0.75;
  static const barsHeight = 60.0;

  pw.TextStyle _s(pw.Font font, double size, [PdfColor colour = ink]) =>
      pw.TextStyle(font: font, fontSize: size, color: colour);

  /// The lodging name in the wordmark, and "LODGING" under it.
  pw.TextStyle get brandName => _s(fonts.brandName, 26);
  pw.TextStyle get brandWord => pw.TextStyle(
    font: fonts.brandWord,
    fontSize: 9,
    letterSpacing: 9 * 0.3,
    color: ink,
  );

  /// "Monthly report", the month under it, a section's title.
  pw.TextStyle get title => _s(fonts.heading, 16);
  pw.TextStyle get month => _s(fonts.bodyStrong, 11, soft);
  pw.TextStyle get section => _s(fonts.heading, 13);

  /// A card's title over its rule; a subheading inside a card.
  pw.TextStyle get cardTitle => _s(fonts.bodyStrong, 9, muted);
  pw.TextStyle get subheading => _s(fonts.bodyStrong, 9, soft);

  /// A line: its label, its figure, the smaller words under the label; a
  /// strong line (a person, net revenue) is bigger.
  pw.TextStyle get label => _s(fonts.body, 9.5, soft);
  pw.TextStyle get value => _s(fonts.monoStrong, 9.5);
  pw.TextStyle get strongLabel => _s(fonts.bodyStrong, 10.5);
  pw.TextStyle get strongValue => _s(fonts.monoStrong, 14);
  pw.TextStyle get detail => _s(fonts.body, 8, muted);

  /// "No internet: the figures as loaded …".
  pw.TextStyle get notice => _s(fonts.bodyStrong, 9.5);
}
