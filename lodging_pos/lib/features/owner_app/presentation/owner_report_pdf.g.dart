// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'owner_report_pdf.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(reportPdfOutput)
final reportPdfOutputProvider = ReportPdfOutputProvider._();

final class ReportPdfOutputProvider
    extends
        $FunctionalProvider<ReportPdfOutput, ReportPdfOutput, ReportPdfOutput>
    with $Provider<ReportPdfOutput> {
  ReportPdfOutputProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reportPdfOutputProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reportPdfOutputHash();

  @$internal
  @override
  $ProviderElement<ReportPdfOutput> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ReportPdfOutput create(Ref ref) {
    return reportPdfOutput(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReportPdfOutput value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReportPdfOutput>(value),
    );
  }
}

String _$reportPdfOutputHash() => r'bcbd827c4ac6e822fd117bd7a1dd6705ba21bfd9';

/// The receipt's fonts, from the app's own assets, for the report's PDF.

@ProviderFor(reportFonts)
final reportFontsProvider = ReportFontsProvider._();

/// The receipt's fonts, from the app's own assets, for the report's PDF.

final class ReportFontsProvider
    extends
        $FunctionalProvider<
          AsyncValue<ReceiptFonts>,
          ReceiptFonts,
          FutureOr<ReceiptFonts>
        >
    with $FutureModifier<ReceiptFonts>, $FutureProvider<ReceiptFonts> {
  /// The receipt's fonts, from the app's own assets, for the report's PDF.
  ReportFontsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reportFontsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reportFontsHash();

  @$internal
  @override
  $FutureProviderElement<ReceiptFonts> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ReceiptFonts> create(Ref ref) {
    return reportFonts(ref);
  }
}

String _$reportFontsHash() => r'5259db257a77411a4ecb77f6cb40b006d115353b';
