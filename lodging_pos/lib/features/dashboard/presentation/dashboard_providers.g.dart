// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dashboard_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(dashboardRepository)
final dashboardRepositoryProvider = DashboardRepositoryProvider._();

final class DashboardRepositoryProvider
    extends
        $FunctionalProvider<
          DashboardRepository,
          DashboardRepository,
          DashboardRepository
        >
    with $Provider<DashboardRepository> {
  DashboardRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dashboardRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dashboardRepositoryHash();

  @$internal
  @override
  $ProviderElement<DashboardRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DashboardRepository create(Ref ref) {
    return dashboardRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DashboardRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DashboardRepository>(value),
    );
  }
}

String _$dashboardRepositoryHash() =>
    r'e06e89b2e8d4669bf60cec2b990bf63940ff723f';

/// Read again whenever a payment, refund, void, stay, charge or price
/// request changes.

@ProviderFor(todayData)
final todayDataProvider = TodayDataProvider._();

/// Read again whenever a payment, refund, void, stay, charge or price
/// request changes.

final class TodayDataProvider
    extends
        $FunctionalProvider<
          AsyncValue<TodayData>,
          TodayData,
          FutureOr<TodayData>
        >
    with $FutureModifier<TodayData>, $FutureProvider<TodayData> {
  /// Read again whenever a payment, refund, void, stay, charge or price
  /// request changes.
  TodayDataProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'todayDataProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$todayDataHash();

  @$internal
  @override
  $FutureProviderElement<TodayData> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<TodayData> create(Ref ref) {
    return todayData(ref);
  }
}

String _$todayDataHash() => r'1ea3c303d1a31194d3bdecd5ab66a7ffd9a199f8';

/// Today's "Drawer should hold" (v2 PR 9a), for [Permission.viewShiftTotals]
/// users only (null for anyone else, and before the starting cash). Read
/// again whenever the drawer's chain or Today's money changes.

@ProviderFor(todayDrawer)
final todayDrawerProvider = TodayDrawerProvider._();

/// Today's "Drawer should hold" (v2 PR 9a), for [Permission.viewShiftTotals]
/// users only (null for anyone else, and before the starting cash). Read
/// again whenever the drawer's chain or Today's money changes.

final class TodayDrawerProvider
    extends
        $FunctionalProvider<
          AsyncValue<DrawerHold?>,
          DrawerHold?,
          FutureOr<DrawerHold?>
        >
    with $FutureModifier<DrawerHold?>, $FutureProvider<DrawerHold?> {
  /// Today's "Drawer should hold" (v2 PR 9a), for [Permission.viewShiftTotals]
  /// users only (null for anyone else, and before the starting cash). Read
  /// again whenever the drawer's chain or Today's money changes.
  TodayDrawerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'todayDrawerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$todayDrawerHash();

  @$internal
  @override
  $FutureProviderElement<DrawerHold?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<DrawerHold?> create(Ref ref) {
    return todayDrawer(ref);
  }
}

String _$todayDrawerHash() => r'520c45300a41135803e1228460c8216c63ddc4a8';
