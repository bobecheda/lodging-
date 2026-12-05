// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'owner_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The Supabase project, from `secrets.json` at build time; null in a build
/// without it (the sign-in screen says so).

@ProviderFor(ownerCloud)
final ownerCloudProvider = OwnerCloudProvider._();

/// The Supabase project, from `secrets.json` at build time; null in a build
/// without it (the sign-in screen says so).

final class OwnerCloudProvider
    extends $FunctionalProvider<OwnerCloud?, OwnerCloud?, OwnerCloud?>
    with $Provider<OwnerCloud?> {
  /// The Supabase project, from `secrets.json` at build time; null in a build
  /// without it (the sign-in screen says so).
  OwnerCloudProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerCloudProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerCloudHash();

  @$internal
  @override
  $ProviderElement<OwnerCloud?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OwnerCloud? create(Ref ref) {
    return ownerCloud(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerCloud? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerCloud?>(value),
    );
  }
}

String _$ownerCloudHash() => r'15c8511eeecc5a8b72e284fff545d3806a5c9a35';

/// The phone's clock corrected to the server's on every load: every "now"
/// on the phone comes from here.

@ProviderFor(ownerClock)
final ownerClockProvider = OwnerClockProvider._();

/// The phone's clock corrected to the server's on every load: every "now"
/// on the phone comes from here.

final class OwnerClockProvider
    extends $FunctionalProvider<ServerClock, ServerClock, ServerClock>
    with $Provider<ServerClock> {
  /// The phone's clock corrected to the server's on every load: every "now"
  /// on the phone comes from here.
  OwnerClockProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerClockProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerClockHash();

  @$internal
  @override
  $ProviderElement<ServerClock> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ServerClock create(Ref ref) {
    return ownerClock(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ServerClock value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ServerClock>(value),
    );
  }
}

String _$ownerClockHash() => r'e5aa7828330f6378de9b852686b1c00cddfe1693';

/// How often Today reloads while open; null turns the timer off (tests).

@ProviderFor(ownerRefreshInterval)
final ownerRefreshIntervalProvider = OwnerRefreshIntervalProvider._();

/// How often Today reloads while open; null turns the timer off (tests).

final class OwnerRefreshIntervalProvider
    extends $FunctionalProvider<Duration?, Duration?, Duration?>
    with $Provider<Duration?> {
  /// How often Today reloads while open; null turns the timer off (tests).
  OwnerRefreshIntervalProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerRefreshIntervalProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerRefreshIntervalHash();

  @$internal
  @override
  $ProviderElement<Duration?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Duration? create(Ref ref) {
    return ownerRefreshInterval(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Duration? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Duration?>(value),
    );
  }
}

String _$ownerRefreshIntervalHash() =>
    r'2f196cdec7db508c6c30b6350ffe7b73f8b83946';

/// The owner's sign-in on this phone: kept until Sign out (or until the
/// cloud stops renewing it, e.g. after a password change elsewhere).

@ProviderFor(OwnerSession)
final ownerSessionProvider = OwnerSessionProvider._();

/// The owner's sign-in on this phone: kept until Sign out (or until the
/// cloud stops renewing it, e.g. after a password change elsewhere).
final class OwnerSessionProvider
    extends $AsyncNotifierProvider<OwnerSession, OwnerSignIn?> {
  /// The owner's sign-in on this phone: kept until Sign out (or until the
  /// cloud stops renewing it, e.g. after a password change elsewhere).
  OwnerSessionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerSessionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerSessionHash();

  @$internal
  @override
  OwnerSession create() => OwnerSession();
}

String _$ownerSessionHash() => r'd0520151e04a706dd60ea9c44cd637ce19f9d91b';

/// The owner's sign-in on this phone: kept until Sign out (or until the
/// cloud stops renewing it, e.g. after a password change elsewhere).

abstract class _$OwnerSession extends $AsyncNotifier<OwnerSignIn?> {
  FutureOr<OwnerSignIn?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<OwnerSignIn?>, OwnerSignIn?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<OwnerSignIn?>, OwnerSignIn?>,
              AsyncValue<OwnerSignIn?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Today: loaded on open, again on return to the app (the shell), on a
/// pull and every [ownerRefreshInterval]. Null once signed out: the
/// figures are dropped.

@ProviderFor(OwnerTodayData)
final ownerTodayDataProvider = OwnerTodayDataProvider._();

/// Today: loaded on open, again on return to the app (the shell), on a
/// pull and every [ownerRefreshInterval]. Null once signed out: the
/// figures are dropped.
final class OwnerTodayDataProvider
    extends $AsyncNotifierProvider<OwnerTodayData, OwnerSnapshot?> {
  /// Today: loaded on open, again on return to the app (the shell), on a
  /// pull and every [ownerRefreshInterval]. Null once signed out: the
  /// figures are dropped.
  OwnerTodayDataProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerTodayDataProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerTodayDataHash();

  @$internal
  @override
  OwnerTodayData create() => OwnerTodayData();
}

String _$ownerTodayDataHash() => r'5d8266ce3e434e1dd9f3df699d932c3c7d33daf9';

/// Today: loaded on open, again on return to the app (the shell), on a
/// pull and every [ownerRefreshInterval]. Null once signed out: the
/// figures are dropped.

abstract class _$OwnerTodayData extends $AsyncNotifier<OwnerSnapshot?> {
  FutureOr<OwnerSnapshot?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<OwnerSnapshot?>, OwnerSnapshot?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<OwnerSnapshot?>, OwnerSnapshot?>,
              AsyncValue<OwnerSnapshot?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ownerMoreRepository)
final ownerMoreRepositoryProvider = OwnerMoreRepositoryProvider._();

final class OwnerMoreRepositoryProvider
    extends
        $FunctionalProvider<
          OwnerMoreRepository,
          OwnerMoreRepository,
          OwnerMoreRepository
        >
    with $Provider<OwnerMoreRepository> {
  OwnerMoreRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerMoreRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerMoreRepositoryHash();

  @$internal
  @override
  $ProviderElement<OwnerMoreRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OwnerMoreRepository create(Ref ref) {
    return ownerMoreRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerMoreRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerMoreRepository>(value),
    );
  }
}

String _$ownerMoreRepositoryHash() =>
    r'48af26399190ad16a73b769b35c3dd25fdf917c5';

@ProviderFor(ownerCashRepository)
final ownerCashRepositoryProvider = OwnerCashRepositoryProvider._();

final class OwnerCashRepositoryProvider
    extends
        $FunctionalProvider<
          OwnerCashRepository,
          OwnerCashRepository,
          OwnerCashRepository
        >
    with $Provider<OwnerCashRepository> {
  OwnerCashRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerCashRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerCashRepositoryHash();

  @$internal
  @override
  $ProviderElement<OwnerCashRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OwnerCashRepository create(Ref ref) {
    return ownerCashRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerCashRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerCashRepository>(value),
    );
  }
}

String _$ownerCashRepositoryHash() =>
    r'9bda1eee84102ef8efdc3ab08db43bbf7551f27e';

/// More → Cash: loaded when shown, again on a pull and after a decision.

@ProviderFor(OwnerCashData)
final ownerCashDataProvider = OwnerCashDataProvider._();

/// More → Cash: loaded when shown, again on a pull and after a decision.
final class OwnerCashDataProvider
    extends $AsyncNotifierProvider<OwnerCashData, OwnerCashSnapshot?> {
  /// More → Cash: loaded when shown, again on a pull and after a decision.
  OwnerCashDataProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerCashDataProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerCashDataHash();

  @$internal
  @override
  OwnerCashData create() => OwnerCashData();
}

String _$ownerCashDataHash() => r'4a54baedd35092340652be75c6f1812ea4431a41';

/// More → Cash: loaded when shown, again on a pull and after a decision.

abstract class _$OwnerCashData extends $AsyncNotifier<OwnerCashSnapshot?> {
  FutureOr<OwnerCashSnapshot?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<OwnerCashSnapshot?>, OwnerCashSnapshot?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<OwnerCashSnapshot?>, OwnerCashSnapshot?>,
              AsyncValue<OwnerCashSnapshot?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ownerReportsRepository)
final ownerReportsRepositoryProvider = OwnerReportsRepositoryProvider._();

final class OwnerReportsRepositoryProvider
    extends
        $FunctionalProvider<
          OwnerReportsRepository,
          OwnerReportsRepository,
          OwnerReportsRepository
        >
    with $Provider<OwnerReportsRepository> {
  OwnerReportsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerReportsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerReportsRepositoryHash();

  @$internal
  @override
  $ProviderElement<OwnerReportsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OwnerReportsRepository create(Ref ref) {
    return ownerReportsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerReportsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerReportsRepository>(value),
    );
  }
}

String _$ownerReportsRepositoryHash() =>
    r'ed484b8acd3d8ebb3e24f6138fd008dec8f8f7b5';

/// More → Reports: [month]'s rows (null: this month), loaded when shown
/// and again on a pull.

@ProviderFor(OwnerReportData)
final ownerReportDataProvider = OwnerReportDataFamily._();

/// More → Reports: [month]'s rows (null: this month), loaded when shown
/// and again on a pull.
final class OwnerReportDataProvider
    extends $AsyncNotifierProvider<OwnerReportData, OwnerReportSnapshot?> {
  /// More → Reports: [month]'s rows (null: this month), loaded when shown
  /// and again on a pull.
  OwnerReportDataProvider._({
    required OwnerReportDataFamily super.from,
    required ReportMonth? super.argument,
  }) : super(
         retry: null,
         name: r'ownerReportDataProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ownerReportDataHash();

  @override
  String toString() {
    return r'ownerReportDataProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  OwnerReportData create() => OwnerReportData();

  @override
  bool operator ==(Object other) {
    return other is OwnerReportDataProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ownerReportDataHash() => r'4cfe646bc327b2bb29e84f0051c4a9f8eb04c547';

/// More → Reports: [month]'s rows (null: this month), loaded when shown
/// and again on a pull.

final class OwnerReportDataFamily extends $Family
    with
        $ClassFamilyOverride<
          OwnerReportData,
          AsyncValue<OwnerReportSnapshot?>,
          OwnerReportSnapshot?,
          FutureOr<OwnerReportSnapshot?>,
          ReportMonth?
        > {
  OwnerReportDataFamily._()
    : super(
        retry: null,
        name: r'ownerReportDataProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// More → Reports: [month]'s rows (null: this month), loaded when shown
  /// and again on a pull.

  OwnerReportDataProvider call(ReportMonth? month) =>
      OwnerReportDataProvider._(argument: month, from: this);

  @override
  String toString() => r'ownerReportDataProvider';
}

/// More → Reports: [month]'s rows (null: this month), loaded when shown
/// and again on a pull.

abstract class _$OwnerReportData extends $AsyncNotifier<OwnerReportSnapshot?> {
  late final _$args = ref.$arg as ReportMonth?;
  ReportMonth? get month => _$args;

  FutureOr<OwnerReportSnapshot?> build(ReportMonth? month);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<OwnerReportSnapshot?>, OwnerReportSnapshot?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<OwnerReportSnapshot?>,
                OwnerReportSnapshot?
              >,
              AsyncValue<OwnerReportSnapshot?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// More → Staff.

@ProviderFor(ownerStaff)
final ownerStaffProvider = OwnerStaffProvider._();

/// More → Staff.

final class OwnerStaffProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<OwnerStaffMember>>,
          List<OwnerStaffMember>,
          FutureOr<List<OwnerStaffMember>>
        >
    with
        $FutureModifier<List<OwnerStaffMember>>,
        $FutureProvider<List<OwnerStaffMember>> {
  /// More → Staff.
  OwnerStaffProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerStaffProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerStaffHash();

  @$internal
  @override
  $FutureProviderElement<List<OwnerStaffMember>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<OwnerStaffMember>> create(Ref ref) {
    return ownerStaff(ref);
  }
}

String _$ownerStaffHash() => r'b0103a942037ad0481590565e64cedc385890a12';

/// More → Audit trail, for [filter]; the desks' device ids say "on the
/// desk".

@ProviderFor(ownerAudit)
final ownerAuditProvider = OwnerAuditFamily._();

/// More → Audit trail, for [filter]; the desks' device ids say "on the
/// desk".

final class OwnerAuditProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<OwnerAuditEntry>>,
          List<OwnerAuditEntry>,
          FutureOr<List<OwnerAuditEntry>>
        >
    with
        $FutureModifier<List<OwnerAuditEntry>>,
        $FutureProvider<List<OwnerAuditEntry>> {
  /// More → Audit trail, for [filter]; the desks' device ids say "on the
  /// desk".
  OwnerAuditProvider._({
    required OwnerAuditFamily super.from,
    required AuditFilter super.argument,
  }) : super(
         retry: null,
         name: r'ownerAuditProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ownerAuditHash();

  @override
  String toString() {
    return r'ownerAuditProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<OwnerAuditEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<OwnerAuditEntry>> create(Ref ref) {
    final argument = this.argument as AuditFilter;
    return ownerAudit(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is OwnerAuditProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ownerAuditHash() => r'f478d2b0ef8880b9db9d2eb2b3bf0e45455fc726';

/// More → Audit trail, for [filter]; the desks' device ids say "on the
/// desk".

final class OwnerAuditFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<OwnerAuditEntry>>,
          AuditFilter
        > {
  OwnerAuditFamily._()
    : super(
        retry: null,
        name: r'ownerAuditProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// More → Audit trail, for [filter]; the desks' device ids say "on the
  /// desk".

  OwnerAuditProvider call(AuditFilter filter) =>
      OwnerAuditProvider._(argument: filter, from: this);

  @override
  String toString() => r'ownerAuditProvider';
}

@ProviderFor(ownerPricesRepository)
final ownerPricesRepositoryProvider = OwnerPricesRepositoryProvider._();

final class OwnerPricesRepositoryProvider
    extends
        $FunctionalProvider<
          OwnerPricesRepository,
          OwnerPricesRepository,
          OwnerPricesRepository
        >
    with $Provider<OwnerPricesRepository> {
  OwnerPricesRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerPricesRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerPricesRepositoryHash();

  @$internal
  @override
  $ProviderElement<OwnerPricesRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OwnerPricesRepository create(Ref ref) {
    return ownerPricesRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerPricesRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerPricesRepository>(value),
    );
  }
}

String _$ownerPricesRepositoryHash() =>
    r'2d3755562ab28bfd36f9efd98319d9324e02ad1e';

@ProviderFor(ownerRefundsRepository)
final ownerRefundsRepositoryProvider = OwnerRefundsRepositoryProvider._();

final class OwnerRefundsRepositoryProvider
    extends
        $FunctionalProvider<
          OwnerRefundsRepository,
          OwnerRefundsRepository,
          OwnerRefundsRepository
        >
    with $Provider<OwnerRefundsRepository> {
  OwnerRefundsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ownerRefundsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ownerRefundsRepositoryHash();

  @$internal
  @override
  $ProviderElement<OwnerRefundsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OwnerRefundsRepository create(Ref ref) {
    return ownerRefundsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OwnerRefundsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OwnerRefundsRepository>(value),
    );
  }
}

String _$ownerRefundsRepositoryHash() =>
    r'3f00b3a63e6248ecda9ae67a122231ae1f050d4e';

/// One refund's detail, read when its screen opens.

@ProviderFor(ownerRefund)
final ownerRefundProvider = OwnerRefundFamily._();

/// One refund's detail, read when its screen opens.

final class OwnerRefundProvider
    extends
        $FunctionalProvider<
          AsyncValue<OwnerRefund>,
          OwnerRefund,
          FutureOr<OwnerRefund>
        >
    with $FutureModifier<OwnerRefund>, $FutureProvider<OwnerRefund> {
  /// One refund's detail, read when its screen opens.
  OwnerRefundProvider._({
    required OwnerRefundFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'ownerRefundProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ownerRefundHash();

  @override
  String toString() {
    return r'ownerRefundProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<OwnerRefund> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<OwnerRefund> create(Ref ref) {
    final argument = this.argument as String;
    return ownerRefund(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is OwnerRefundProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ownerRefundHash() => r'c2a04da6ccb1407f20778de6cc8821d69983ebcb';

/// One refund's detail, read when its screen opens.

final class OwnerRefundFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<OwnerRefund>, String> {
  OwnerRefundFamily._()
    : super(
        retry: null,
        name: r'ownerRefundProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One refund's detail, read when its screen opens.

  OwnerRefundProvider call(String refundId) =>
      OwnerRefundProvider._(argument: refundId, from: this);

  @override
  String toString() => r'ownerRefundProvider';
}
