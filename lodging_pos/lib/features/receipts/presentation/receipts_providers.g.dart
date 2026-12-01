// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'receipts_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(receiptsRepository)
final receiptsRepositoryProvider = ReceiptsRepositoryProvider._();

final class ReceiptsRepositoryProvider
    extends
        $FunctionalProvider<
          ReceiptsRepository,
          ReceiptsRepository,
          ReceiptsRepository
        >
    with $Provider<ReceiptsRepository> {
  ReceiptsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'receiptsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$receiptsRepositoryHash();

  @$internal
  @override
  $ProviderElement<ReceiptsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ReceiptsRepository create(Ref ref) {
    return receiptsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReceiptsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReceiptsRepository>(value),
    );
  }
}

String _$receiptsRepositoryHash() =>
    r'8f3ea0110616264b17ccbff4d429f23912de7b3a';

/// One receipt, watched: it turns into a COPY as soon as it's printed.

@ProviderFor(receipt)
final receiptProvider = ReceiptFamily._();

/// One receipt, watched: it turns into a COPY as soon as it's printed.

final class ReceiptProvider
    extends $FunctionalProvider<AsyncValue<Receipt>, Receipt, Stream<Receipt>>
    with $FutureModifier<Receipt>, $StreamProvider<Receipt> {
  /// One receipt, watched: it turns into a COPY as soon as it's printed.
  ReceiptProvider._({
    required ReceiptFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'receiptProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$receiptHash();

  @override
  String toString() {
    return r'receiptProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<Receipt> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<Receipt> create(Ref ref) {
    final argument = this.argument as String;
    return receipt(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ReceiptProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$receiptHash() => r'9cecc7b74aa2a39a1631e3cef425cb15f4c0c6e8';

/// One receipt, watched: it turns into a COPY as soon as it's printed.

final class ReceiptFamily extends $Family
    with $FunctionalFamilyOverride<Stream<Receipt>, String> {
  ReceiptFamily._()
    : super(
        retry: null,
        name: r'receiptProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One receipt, watched: it turns into a COPY as soon as it's printed.

  ReceiptProvider call(String paymentId) =>
      ReceiptProvider._(argument: paymentId, from: this);

  @override
  String toString() => r'receiptProvider';
}

/// The Receipts table for what's typed in its search box, down to [until]
/// ("Show older"; null: the first page). v2 PR 8a.

@ProviderFor(receiptPage)
final receiptPageProvider = ReceiptPageFamily._();

/// The Receipts table for what's typed in its search box, down to [until]
/// ("Show older"; null: the first page). v2 PR 8a.

final class ReceiptPageProvider
    extends
        $FunctionalProvider<
          AsyncValue<ReceiptPage>,
          ReceiptPage,
          Stream<ReceiptPage>
        >
    with $FutureModifier<ReceiptPage>, $StreamProvider<ReceiptPage> {
  /// The Receipts table for what's typed in its search box, down to [until]
  /// ("Show older"; null: the first page). v2 PR 8a.
  ReceiptPageProvider._({
    required ReceiptPageFamily super.from,
    required (String, ReceiptKey?) super.argument,
  }) : super(
         retry: null,
         name: r'receiptPageProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$receiptPageHash();

  @override
  String toString() {
    return r'receiptPageProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<ReceiptPage> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<ReceiptPage> create(Ref ref) {
    final argument = this.argument as (String, ReceiptKey?);
    return receiptPage(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is ReceiptPageProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$receiptPageHash() => r'70c496bc0869c0ced75495374d9fac07e02ce709';

/// The Receipts table for what's typed in its search box, down to [until]
/// ("Show older"; null: the first page). v2 PR 8a.

final class ReceiptPageFamily extends $Family
    with $FunctionalFamilyOverride<Stream<ReceiptPage>, (String, ReceiptKey?)> {
  ReceiptPageFamily._()
    : super(
        retry: null,
        name: r'receiptPageProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The Receipts table for what's typed in its search box, down to [until]
  /// ("Show older"; null: the first page). v2 PR 8a.

  ReceiptPageProvider call(String text, ReceiptKey? until) =>
      ReceiptPageProvider._(argument: (text, until), from: this);

  @override
  String toString() => r'receiptPageProvider';
}

/// The bundled fonts, embedded in every receipt PDF.

@ProviderFor(receiptFonts)
final receiptFontsProvider = ReceiptFontsProvider._();

/// The bundled fonts, embedded in every receipt PDF.

final class ReceiptFontsProvider
    extends
        $FunctionalProvider<
          AsyncValue<ReceiptFonts>,
          ReceiptFonts,
          FutureOr<ReceiptFonts>
        >
    with $FutureModifier<ReceiptFonts>, $FutureProvider<ReceiptFonts> {
  /// The bundled fonts, embedded in every receipt PDF.
  ReceiptFontsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'receiptFontsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$receiptFontsHash();

  @$internal
  @override
  $FutureProviderElement<ReceiptFonts> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ReceiptFonts> create(Ref ref) {
    return receiptFonts(ref);
  }
}

String _$receiptFontsHash() => r'721b410fa36ede041342827a21746f8b069c24ed';

@ProviderFor(receiptOutput)
final receiptOutputProvider = ReceiptOutputProvider._();

final class ReceiptOutputProvider
    extends $FunctionalProvider<ReceiptOutput, ReceiptOutput, ReceiptOutput>
    with $Provider<ReceiptOutput> {
  ReceiptOutputProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'receiptOutputProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$receiptOutputHash();

  @$internal
  @override
  $ProviderElement<ReceiptOutput> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ReceiptOutput create(Ref ref) {
    return receiptOutput(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReceiptOutput value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReceiptOutput>(value),
    );
  }
}

String _$receiptOutputHash() => r'70c2a3eda9987282debfbe58558c76741814539a';
