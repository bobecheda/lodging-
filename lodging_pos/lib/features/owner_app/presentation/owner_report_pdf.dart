import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/theme/receipt_print_style.dart';

part 'owner_report_pdf.g.dart';

/// Where the report's PDF goes (PR 10c): the phone's share sheet (on the
/// web build, a download). Tests replace it.
abstract interface class ReportPdfOutput {
  /// Offers [pdf] as [fileName] to save, send or print.
  Future<void> share(Uint8List pdf, {required String fileName});
}

/// The device's share sheet, through `printing`.
final class DeviceReportPdfOutput implements ReportPdfOutput {
  const DeviceReportPdfOutput();

  @override
  Future<void> share(Uint8List pdf, {required String fileName}) =>
      Printing.sharePdf(bytes: pdf, filename: fileName);
}

@Riverpod(keepAlive: true)
ReportPdfOutput reportPdfOutput(Ref ref) => const DeviceReportPdfOutput();

/// The receipt's fonts, from the app's own assets, for the report's PDF.
@Riverpod(keepAlive: true)
Future<ReceiptFonts> reportFonts(Ref ref) => ReceiptFonts.load(rootBundle);
