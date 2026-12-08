// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'catch_up.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The refusal screen's last step (story/desk-db-guards-3): the owner
/// brings the records back with the technician's code. What it says, in
/// plain words.
/// The last catch-up, shown once on the sign-in screen that follows it;
/// cleared by the next sign-in.

@ProviderFor(CaughtUp)
final caughtUpProvider = CaughtUpProvider._();

/// The refusal screen's last step (story/desk-db-guards-3): the owner
/// brings the records back with the technician's code. What it says, in
/// plain words.
/// The last catch-up, shown once on the sign-in screen that follows it;
/// cleared by the next sign-in.
final class CaughtUpProvider
    extends $NotifierProvider<CaughtUp, CatchUpReport?> {
  /// The refusal screen's last step (story/desk-db-guards-3): the owner
  /// brings the records back with the technician's code. What it says, in
  /// plain words.
  /// The last catch-up, shown once on the sign-in screen that follows it;
  /// cleared by the next sign-in.
  CaughtUpProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'caughtUpProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$caughtUpHash();

  @$internal
  @override
  CaughtUp create() => CaughtUp();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CatchUpReport? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CatchUpReport?>(value),
    );
  }
}

String _$caughtUpHash() => r'02a562560ef3c91be52f8ba0b4aad248fbc76615';

/// The refusal screen's last step (story/desk-db-guards-3): the owner
/// brings the records back with the technician's code. What it says, in
/// plain words.
/// The last catch-up, shown once on the sign-in screen that follows it;
/// cleared by the next sign-in.

abstract class _$CaughtUp extends $Notifier<CatchUpReport?> {
  CatchUpReport? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CatchUpReport?, CatchUpReport?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CatchUpReport?, CatchUpReport?>,
              CatchUpReport?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
