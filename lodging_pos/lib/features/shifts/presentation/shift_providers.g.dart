// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'shift_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(shiftRepository)
final shiftRepositoryProvider = ShiftRepositoryProvider._();

final class ShiftRepositoryProvider
    extends
        $FunctionalProvider<ShiftRepository, ShiftRepository, ShiftRepository>
    with $Provider<ShiftRepository> {
  ShiftRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shiftRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shiftRepositoryHash();

  @$internal
  @override
  $ProviderElement<ShiftRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ShiftRepository create(Ref ref) {
    return shiftRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ShiftRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ShiftRepository>(value),
    );
  }
}

String _$shiftRepositoryHash() => r'a14bc8d89bcd8cb289bb77a3c597ebfae2adc695';

/// The open shift on this device, if any.

@ProviderFor(CurrentShift)
final currentShiftProvider = CurrentShiftProvider._();

/// The open shift on this device, if any.
final class CurrentShiftProvider
    extends $AsyncNotifierProvider<CurrentShift, OpenShift?> {
  /// The open shift on this device, if any.
  CurrentShiftProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentShiftProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentShiftHash();

  @$internal
  @override
  CurrentShift create() => CurrentShift();
}

String _$currentShiftHash() => r'380c322c01bd2f11887c9ca34aa87b32256a8728';

/// The open shift on this device, if any.

abstract class _$CurrentShift extends $AsyncNotifier<OpenShift?> {
  FutureOr<OpenShift?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<OpenShift?>, OpenShift?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<OpenShift?>, OpenShift?>,
              AsyncValue<OpenShift?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether the signed-in receptionist has continued (or opened) their shift
/// in this sign-in. Resets on every sign-in, so returning to an open shift
/// always shows the resume card first.

@ProviderFor(ShiftContinued)
final shiftContinuedProvider = ShiftContinuedProvider._();

/// Whether the signed-in receptionist has continued (or opened) their shift
/// in this sign-in. Resets on every sign-in, so returning to an open shift
/// always shows the resume card first.
final class ShiftContinuedProvider
    extends $NotifierProvider<ShiftContinued, bool> {
  /// Whether the signed-in receptionist has continued (or opened) their shift
  /// in this sign-in. Resets on every sign-in, so returning to an open shift
  /// always shows the resume card first.
  ShiftContinuedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shiftContinuedProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shiftContinuedHash();

  @$internal
  @override
  ShiftContinued create() => ShiftContinued();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$shiftContinuedHash() => r'cc3f29cc007f479e421e60f0636efb0b657774c6';

/// Whether the signed-in receptionist has continued (or opened) their shift
/// in this sign-in. Resets on every sign-in, so returning to an open shift
/// always shows the resume card first.

abstract class _$ShiftContinued extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Drawer checks and collections (Story B2). Kept alive: it remembers which
/// co-signs were used.

@ProviderFor(drawerRepository)
final drawerRepositoryProvider = DrawerRepositoryProvider._();

/// Drawer checks and collections (Story B2). Kept alive: it remembers which
/// co-signs were used.

final class DrawerRepositoryProvider
    extends
        $FunctionalProvider<
          DrawerRepository,
          DrawerRepository,
          DrawerRepository
        >
    with $Provider<DrawerRepository> {
  /// Drawer checks and collections (Story B2). Kept alive: it remembers which
  /// co-signs were used.
  DrawerRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'drawerRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$drawerRepositoryHash();

  @$internal
  @override
  $ProviderElement<DrawerRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DrawerRepository create(Ref ref) {
    return drawerRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DrawerRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DrawerRepository>(value),
    );
  }
}

String _$drawerRepositoryHash() => r'3e8de31c6b7e5e79abf5d409d4675e6cb3498d82';

/// Cash reviews (Story B3): cloud-first once the desk is connected.

@ProviderFor(cashReviewsRepository)
final cashReviewsRepositoryProvider = CashReviewsRepositoryProvider._();

/// Cash reviews (Story B3): cloud-first once the desk is connected.

final class CashReviewsRepositoryProvider
    extends
        $FunctionalProvider<
          CashReviewsRepository,
          CashReviewsRepository,
          CashReviewsRepository
        >
    with $Provider<CashReviewsRepository> {
  /// Cash reviews (Story B3): cloud-first once the desk is connected.
  CashReviewsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'cashReviewsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$cashReviewsRepositoryHash();

  @$internal
  @override
  $ProviderElement<CashReviewsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CashReviewsRepository create(Ref ref) {
    return cashReviewsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CashReviewsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CashReviewsRepository>(value),
    );
  }
}

String _$cashReviewsRepositoryHash() =>
    r'a6e063f7e119d4e9e5fee6ffae669f2145fe30ec';

/// The Cash page's data (v2 PR 7a; the builder, `cashPageOf`, is shared
/// with the phone since 9c), again whenever the chain (or a decision)
/// changes. Empty for anyone without `viewShiftTotals`.

@ProviderFor(cashPage)
final cashPageProvider = CashPageProvider._();

/// The Cash page's data (v2 PR 7a; the builder, `cashPageOf`, is shared
/// with the phone since 9c), again whenever the chain (or a decision)
/// changes. Empty for anyone without `viewShiftTotals`.

final class CashPageProvider
    extends
        $FunctionalProvider<
          AsyncValue<CashPageData>,
          CashPageData,
          FutureOr<CashPageData>
        >
    with $FutureModifier<CashPageData>, $FutureProvider<CashPageData> {
  /// The Cash page's data (v2 PR 7a; the builder, `cashPageOf`, is shared
  /// with the phone since 9c), again whenever the chain (or a decision)
  /// changes. Empty for anyone without `viewShiftTotals`.
  CashPageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'cashPageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$cashPageHash();

  @$internal
  @override
  $FutureProviderElement<CashPageData> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<CashPageData> create(Ref ref) {
    return cashPage(ref);
  }
}

String _$cashPageHash() => r'8258864019c7d54fb707c7d157288d4a2d05ad81';

/// The shift open on this desk, for the On shift card; null when none and
/// for anyone without `viewShiftTotals`.

@ProviderFor(onShift)
final onShiftProvider = OnShiftProvider._();

/// The shift open on this desk, for the On shift card; null when none and
/// for anyone without `viewShiftTotals`.

final class OnShiftProvider
    extends
        $FunctionalProvider<AsyncValue<OnShift?>, OnShift?, FutureOr<OnShift?>>
    with $FutureModifier<OnShift?>, $FutureProvider<OnShift?> {
  /// The shift open on this desk, for the On shift card; null when none and
  /// for anyone without `viewShiftTotals`.
  OnShiftProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'onShiftProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$onShiftHash();

  @$internal
  @override
  $FutureProviderElement<OnShift?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<OnShift?> create(Ref ref) {
    return onShift(ref);
  }
}

String _$onShiftHash() => r'4a1ebb17f13aff6b00c35cada4d33518f3e45842';

/// Shifts left open when a restore was caught up (story/desk-db-guards-4),
/// for their cards on Cash; none for anyone without `viewShiftTotals`.

@ProviderFor(afterRestoreShifts)
final afterRestoreShiftsProvider = AfterRestoreShiftsProvider._();

/// Shifts left open when a restore was caught up (story/desk-db-guards-4),
/// for their cards on Cash; none for anyone without `viewShiftTotals`.

final class AfterRestoreShiftsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<OpenShift>>,
          List<OpenShift>,
          FutureOr<List<OpenShift>>
        >
    with $FutureModifier<List<OpenShift>>, $FutureProvider<List<OpenShift>> {
  /// Shifts left open when a restore was caught up (story/desk-db-guards-4),
  /// for their cards on Cash; none for anyone without `viewShiftTotals`.
  AfterRestoreShiftsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'afterRestoreShiftsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$afterRestoreShiftsHash();

  @$internal
  @override
  $FutureProviderElement<List<OpenShift>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<OpenShift>> create(Ref ref) {
    return afterRestoreShifts(ref);
  }
}

String _$afterRestoreShiftsHash() =>
    r'eb5d0e2462568e8703bf91498a2f88eea7567091';

/// Whether the drawer has been counted at least once (the starting cash).

@ProviderFor(drawerStarted)
final drawerStartedProvider = DrawerStartedProvider._();

/// Whether the drawer has been counted at least once (the starting cash).

final class DrawerStartedProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether the drawer has been counted at least once (the starting cash).
  DrawerStartedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'drawerStartedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$drawerStartedHash();

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    return drawerStarted(ref);
  }
}

String _$drawerStartedHash() => r'7080925121f5c318dcf71602984a9a8bf42f0521';

/// Where [shiftId]'s close is (first count, recount, reason), from the shift
/// itself.

@ProviderFor(closeStage)
final closeStageProvider = CloseStageFamily._();

/// Where [shiftId]'s close is (first count, recount, reason), from the shift
/// itself.

final class CloseStageProvider
    extends
        $FunctionalProvider<
          AsyncValue<CountStage>,
          CountStage,
          FutureOr<CountStage>
        >
    with $FutureModifier<CountStage>, $FutureProvider<CountStage> {
  /// Where [shiftId]'s close is (first count, recount, reason), from the shift
  /// itself.
  CloseStageProvider._({
    required CloseStageFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'closeStageProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$closeStageHash();

  @override
  String toString() {
    return r'closeStageProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<CountStage> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<CountStage> create(Ref ref) {
    final argument = this.argument as String;
    return closeStage(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is CloseStageProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$closeStageHash() => r'723ad26e212657359cef8e6a4a565970447f3f23';

/// Where [shiftId]'s close is (first count, recount, reason), from the shift
/// itself.

final class CloseStageFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<CountStage>, String> {
  CloseStageFamily._()
    : super(
        retry: null,
        name: r'closeStageProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Where [shiftId]'s close is (first count, recount, reason), from the shift
  /// itself.

  CloseStageProvider call(String shiftId) =>
      CloseStageProvider._(argument: shiftId, from: this);

  @override
  String toString() => r'closeStageProvider';
}

/// What the drawer should hold now, for [viewShiftTotals] users only; null
/// for anyone else and before any count.

@ProviderFor(drawerNow)
final drawerNowProvider = DrawerNowProvider._();

/// What the drawer should hold now, for [viewShiftTotals] users only; null
/// for anyone else and before any count.

final class DrawerNowProvider
    extends $FunctionalProvider<AsyncValue<int?>, int?, FutureOr<int?>>
    with $FutureModifier<int?>, $FutureProvider<int?> {
  /// What the drawer should hold now, for [viewShiftTotals] users only; null
  /// for anyone else and before any count.
  DrawerNowProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'drawerNowProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$drawerNowHash();

  @$internal
  @override
  $FutureProviderElement<int?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<int?> create(Ref ref) {
    return drawerNow(ref);
  }
}

String _$drawerNowHash() => r'e70d69b6bc4234e67a88e2118a6efa5d8fa00859';

/// The drawer's chain, newest first, for [viewShiftTotals] users only.

@ProviderFor(drawerChain)
final drawerChainProvider = DrawerChainProvider._();

/// The drawer's chain, newest first, for [viewShiftTotals] users only.

final class DrawerChainProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ChainEntry>>,
          List<ChainEntry>,
          Stream<List<ChainEntry>>
        >
    with $FutureModifier<List<ChainEntry>>, $StreamProvider<List<ChainEntry>> {
  /// The drawer's chain, newest first, for [viewShiftTotals] users only.
  DrawerChainProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'drawerChainProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$drawerChainHash();

  @$internal
  @override
  $StreamProviderElement<List<ChainEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<ChainEntry>> create(Ref ref) {
    return drawerChain(ref);
  }
}

String _$drawerChainHash() => r'93f10763fa6a8fdc0f8f8bbf8658cb1ab3dd0a71';

/// The Cash tab's badge: reviews awaiting a decision the signed-in user may
/// make (v2 PR 3). Zero for anyone without `reviewCash`.

@ProviderFor(cashReviewsToDecide)
final cashReviewsToDecideProvider = CashReviewsToDecideProvider._();

/// The Cash tab's badge: reviews awaiting a decision the signed-in user may
/// make (v2 PR 3). Zero for anyone without `reviewCash`.

final class CashReviewsToDecideProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  /// The Cash tab's badge: reviews awaiting a decision the signed-in user may
  /// make (v2 PR 3). Zero for anyone without `reviewCash`.
  CashReviewsToDecideProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'cashReviewsToDecideProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$cashReviewsToDecideHash();

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    return cashReviewsToDecide(ref);
  }
}

String _$cashReviewsToDecideHash() =>
    r'5d82b66f089cf4fe4d4ae97729b562478172e13b';

/// An open shift by id, for closing someone else's (FD-11).

@ProviderFor(openShiftById)
final openShiftByIdProvider = OpenShiftByIdFamily._();

/// An open shift by id, for closing someone else's (FD-11).

final class OpenShiftByIdProvider
    extends
        $FunctionalProvider<
          AsyncValue<OpenShift?>,
          OpenShift?,
          FutureOr<OpenShift?>
        >
    with $FutureModifier<OpenShift?>, $FutureProvider<OpenShift?> {
  /// An open shift by id, for closing someone else's (FD-11).
  OpenShiftByIdProvider._({
    required OpenShiftByIdFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'openShiftByIdProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$openShiftByIdHash();

  @override
  String toString() {
    return r'openShiftByIdProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<OpenShift?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<OpenShift?> create(Ref ref) {
    final argument = this.argument as String;
    return openShiftById(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is OpenShiftByIdProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$openShiftByIdHash() => r'af9ba93b7f2ee0f9aeaa8112927558f3571ac17e';

/// An open shift by id, for closing someone else's (FD-11).

final class OpenShiftByIdFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<OpenShift?>, String> {
  OpenShiftByIdFamily._()
    : super(
        retry: null,
        name: r'openShiftByIdProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// An open shift by id, for closing someone else's (FD-11).

  OpenShiftByIdProvider call(String shiftId) =>
      OpenShiftByIdProvider._(argument: shiftId, from: this);

  @override
  String toString() => r'openShiftByIdProvider';
}
