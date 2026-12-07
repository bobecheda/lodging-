import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/user_account.dart';
import '../../../core/clock/clock.dart';
import '../../reports/domain/cash_staff.dart';
import '../../reports/domain/monthly_summary.dart';
import '../../reports/domain/occupancy_beds.dart';
import '../../reports/domain/report_month.dart';
import '../../reports/domain/report_rows.dart';
import '../data/owner_cash_repository.dart';
import '../data/owner_reports_repository.dart';
import '../data/owner_cloud.dart';
import '../data/owner_more_repository.dart';
import '../data/owner_prices_repository.dart';
import '../data/owner_refunds_repository.dart';
import '../data/owner_today_repository.dart';
import '../data/server_clock.dart';
import '../data/supabase_owner_cloud.dart';
import '../domain/owner_today.dart';

part 'owner_providers.g.dart';

/// The Supabase project, from `secrets.json` at build time; null in a build
/// without it (the sign-in screen says so).
@Riverpod(keepAlive: true)
OwnerCloud? ownerCloud(Ref ref) {
  const url = String.fromEnvironment('SUPABASE_URL');
  const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  if (url.isEmpty || anonKey.isEmpty) return null;
  return SupabaseOwnerCloud(url: url, anonKey: anonKey);
}

/// The phone's clock corrected to the server's on every load: every "now"
/// on the phone comes from here.
@Riverpod(keepAlive: true)
ServerClock ownerClock(Ref ref) => ServerClock(ref.watch(clockProvider));

/// How often Today reloads while open; null turns the timer off (tests).
@Riverpod(keepAlive: true)
Duration? ownerRefreshInterval(Ref ref) => const Duration(seconds: 60);

/// The owner's sign-in on this phone: kept until Sign out (or until the
/// cloud stops renewing it, e.g. after a password change elsewhere).
@Riverpod(keepAlive: true)
class OwnerSession extends _$OwnerSession {
  @override
  Future<OwnerSignIn?> build() async =>
      await ref.watch(ownerCloudProvider)?.restore();

  /// The cloud ended the last session (not the owner's Sign out): Sign in
  /// says "You were signed out. Sign in again." (v2 PR 9a).
  bool endedByCloud = false;

  /// Throws [OwnerSignInRefused] or [OwnerCloudOffline].
  Future<void> signIn({required String email, required String password}) async {
    final cloud = ref.read(ownerCloudProvider);
    if (cloud == null) return;
    final owner = await cloud.signIn(email: email, password: password);
    endedByCloud = false;
    state = AsyncData(owner);
  }

  Future<void> signOut() async {
    await ref.read(ownerCloudProvider)?.signOut();
    endedByCloud = false;
    state = const AsyncData(null);
  }

  /// The cloud refused the session: back to sign-in, saying so.
  void ended() {
    endedByCloud = true;
    state = const AsyncData(null);
  }
}

/// The signed-in owner as the domain rules see them. The cloud checked the
/// role at sign-in (`app_metadata.role`).
UserAccount ownerAccount(OwnerSignIn owner) => UserAccount(
  id: owner.userId,
  fullName: '',
  username: '',
  role: Role.owner,
  isActive: true,
  mustChangePassword: false,
);

/// Today as last loaded, kept in memory only: shown on as it was (marked
/// offline) while the phone can't reach the cloud.
final class OwnerSnapshot {
  const OwnerSnapshot(
    this.today, {
    required this.loadedAt,
    this.offline = false,
  });
  final OwnerToday today;

  /// UTC.
  final DateTime loadedAt;

  /// The last reload failed for want of a connection.
  final bool offline;
}

/// Today: loaded on open, again on return to the app (the shell), on a
/// pull and every [ownerRefreshInterval]. Null once signed out: the
/// figures are dropped.
@Riverpod(keepAlive: true)
class OwnerTodayData extends _$OwnerTodayData {
  @override
  Future<OwnerSnapshot?> build() async {
    final signedIn = ref.watch(ownerSessionProvider).value;
    if (signedIn == null) return null;
    final every = ref.watch(ownerRefreshIntervalProvider);
    if (every != null) {
      final timer = Timer.periodic(every, (_) => unawaited(refresh()));
      ref.onDispose(timer.cancel);
    }
    return _load();
  }

  Future<OwnerSnapshot> _load() async {
    final cloud = ref.read(ownerCloudProvider)!;
    try {
      // Day, week and month boundaries come from the server's time.
      final now = await ref.read(ownerClockProvider).sync(cloud);
      return OwnerSnapshot(
        await OwnerTodayRepository(cloud).load(now),
        loadedAt: now,
      );
    } on OwnerSignInRefused {
      ref.read(ownerSessionProvider.notifier).ended();
      rethrow;
    }
  }

  /// Loads again; offline, the last figures stay, marked offline. Any
  /// other failure keeps them too, unless there are none yet.
  Future<void> refresh() async {
    if (ref.read(ownerSessionProvider).value == null) return;
    try {
      final next = await _load();
      if (ref.mounted) state = AsyncData(next);
    } on OwnerCloudOffline catch (e, stack) {
      if (!ref.mounted) return;
      final last = state.value;
      state = last == null
          ? AsyncError(e, stack)
          : AsyncData(
              OwnerSnapshot(last.today, loadedAt: last.loadedAt, offline: true),
            );
    } on Exception catch (e, stack) {
      if (ref.mounted && state.value == null) state = AsyncError(e, stack);
    }
  }
}

@Riverpod(keepAlive: true)
OwnerMoreRepository ownerMoreRepository(Ref ref) =>
    OwnerMoreRepository(ref.watch(ownerCloudProvider)!);

@Riverpod(keepAlive: true)
OwnerCashRepository ownerCashRepository(Ref ref) =>
    OwnerCashRepository(ref.watch(ownerCloudProvider)!);

/// More → Cash as last loaded (v2 PR 9c), in memory only; shown on, marked
/// offline, while the phone can't reach the cloud.
final class OwnerCashSnapshot {
  const OwnerCashSnapshot(
    this.cash, {
    required this.loadedAt,
    this.offline = false,
  });
  final OwnerCash cash;

  /// UTC.
  final DateTime loadedAt;
  final bool offline;
}

/// More → Cash: loaded when shown, again on a pull and after a decision.
@riverpod
class OwnerCashData extends _$OwnerCashData {
  @override
  Future<OwnerCashSnapshot?> build() async {
    final signedIn = ref.watch(ownerSessionProvider).value;
    if (signedIn == null) return null;
    return _load(signedIn);
  }

  Future<OwnerCashSnapshot> _load(OwnerSignIn signedIn) async {
    final cloud = ref.read(ownerCloudProvider)!;
    try {
      final now = await ref.read(ownerClockProvider).sync(cloud);
      return OwnerCashSnapshot(
        await ref
            .read(ownerCashRepositoryProvider)
            .load(ownerAccount(signedIn), now),
        loadedAt: now,
      );
    } on OwnerSignInRefused {
      ref.read(ownerSessionProvider.notifier).ended();
      rethrow;
    }
  }

  /// Loads again; offline, the last figures stay, marked offline.
  Future<void> refresh() async {
    final signedIn = ref.read(ownerSessionProvider).value;
    if (signedIn == null) return;
    try {
      final next = await _load(signedIn);
      if (ref.mounted) state = AsyncData(next);
    } on OwnerCloudOffline catch (e, stack) {
      if (!ref.mounted) return;
      final last = state.value;
      state = last == null ? AsyncError(e, stack) : AsyncData(_offline(last));
    } on Exception catch (e, stack) {
      if (ref.mounted && state.value == null) state = AsyncError(e, stack);
    }
  }

  /// A decision found no connection: the figures stay, marked offline.
  void markOffline() {
    if (state.value case final last?) state = AsyncData(_offline(last));
  }

  static OwnerCashSnapshot _offline(OwnerCashSnapshot s) =>
      OwnerCashSnapshot(s.cash, loadedAt: s.loadedAt, offline: true);
}

@Riverpod(keepAlive: true)
OwnerReportsRepository ownerReportsRepository(Ref ref) =>
    OwnerReportsRepository(
      ref.watch(ownerCloudProvider)!,
      ref.watch(ownerCashRepositoryProvider),
    );

/// More → Reports for one month (PR 10), as last loaded, in memory only;
/// shown on, marked offline, while the phone can't reach the cloud.
final class OwnerReportSnapshot {
  const OwnerReportSnapshot({
    required this.month,
    required this.months,
    required this.rows,
    required this.staff,
    required this.loadedAt,
    this.offline = false,
  });

  final ReportMonth month;

  /// The months to pick from, newest first.
  final List<ReportMonth> months;
  final ReportRows rows;

  /// Cash & staff's rows (PR 10b).
  final StaffRows staff;

  /// UTC, the server's: the "to date" of the current month.
  final DateTime loadedAt;
  final bool offline;

  MonthlySummary get summary => monthlySummary(rows, month, now: loadedAt);
  CashStaffReport get cashStaff => cashAndStaff(staff, month, now: loadedAt);
  OccupancyBedsReport get occupancy =>
      occupancyAndBeds(rows, month, now: loadedAt);

  OwnerReportSnapshot get markedOffline => OwnerReportSnapshot(
    month: month,
    months: months,
    rows: rows,
    staff: staff,
    loadedAt: loadedAt,
    offline: true,
  );
}

/// More → Reports: [month]'s rows (null: this month), loaded when shown
/// and again on a pull.
@riverpod
class OwnerReportData extends _$OwnerReportData {
  @override
  Future<OwnerReportSnapshot?> build(ReportMonth? month) async {
    final signedIn = ref.watch(ownerSessionProvider).value;
    if (signedIn == null) return null;
    return _load(signedIn);
  }

  Future<OwnerReportSnapshot> _load(OwnerSignIn signedIn) async {
    final cloud = ref.read(ownerCloudProvider)!;
    final repo = ref.read(ownerReportsRepositoryProvider);
    try {
      final now = await ref.read(ownerClockProvider).sync(cloud);
      final shown = month ?? ReportMonth.of(now);
      return OwnerReportSnapshot(
        month: shown,
        months: reportMonths(firstData: await repo.firstPaymentAt(), now: now),
        rows: await repo.load(shown, now),
        staff: await repo.staff(ownerAccount(signedIn), shown, now),
        loadedAt: now,
      );
    } on OwnerSignInRefused {
      ref.read(ownerSessionProvider.notifier).ended();
      rethrow;
    }
  }

  /// Loads again; offline, the last figures stay, marked offline.
  Future<void> refresh() async {
    final signedIn = ref.read(ownerSessionProvider).value;
    if (signedIn == null) return;
    try {
      final next = await _load(signedIn);
      if (ref.mounted) state = AsyncData(next);
    } on OwnerCloudOffline catch (e, stack) {
      if (!ref.mounted) return;
      final last = state.value;
      state = last == null
          ? AsyncError(e, stack)
          : AsyncData(last.markedOffline);
    } on Exception catch (e, stack) {
      if (ref.mounted && state.value == null) state = AsyncError(e, stack);
    }
  }
}

/// More → Staff.
@riverpod
Future<List<OwnerStaffMember>> ownerStaff(Ref ref) =>
    ref.watch(ownerMoreRepositoryProvider).staff();

/// More → Audit trail, for [filter]; the desks' device ids say "on the
/// desk".
@riverpod
Future<List<OwnerAuditEntry>> ownerAudit(Ref ref, AuditFilter filter) {
  final desks = ref.read(ownerTodayDataProvider).value?.today.desks ?? [];
  return ref
      .watch(ownerMoreRepositoryProvider)
      .audit(filter, deskIds: {for (final d in desks) d.deviceId});
}

@Riverpod(keepAlive: true)
OwnerPricesRepository ownerPricesRepository(Ref ref) =>
    OwnerPricesRepository(ref.watch(ownerCloudProvider)!);

@Riverpod(keepAlive: true)
OwnerRefundsRepository ownerRefundsRepository(Ref ref) =>
    OwnerRefundsRepository(ref.watch(ownerCloudProvider)!);

/// One refund's detail, read when its screen opens.
@riverpod
Future<OwnerRefund> ownerRefund(Ref ref, String refundId) =>
    ref.watch(ownerRefundsRepositoryProvider).detail(refundId);
