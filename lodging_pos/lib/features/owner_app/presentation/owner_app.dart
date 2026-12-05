import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/theme/theme.dart';
import 'owner_beds_screen.dart';
import 'owner_cash_screen.dart';
import 'owner_reports_screen.dart';
import 'owner_money_screen.dart';
import 'owner_more_pages.dart';
import 'owner_more_screen.dart';
import 'owner_prices_screen.dart';
import 'owner_providers.dart';
import 'owner_refund_screen.dart';
import 'owner_shell.dart';
import 'owner_sign_in_screen.dart';
import 'owner_states.dart';
import 'owner_today_screen.dart';

part 'owner_app.g.dart';

/// The owner's phone app (Android and web; `lib/main_owner.dart`): online
/// only, reading the cloud. Nothing it loads is stored on the phone.
class OwnerApp extends ConsumerWidget {
  const OwnerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Lodging · Owner',
    theme: buildLodgingTheme(),
    debugShowCheckedModeBanner: false,
    routerConfig: ref.watch(ownerRouterProvider),
    // On a wide (web) window: a phone-wide column, centred (v2 PR 9a).
    builder: (context, child) => ColoredBox(
      color: LodgingColors.of(context).surface,
      child: Center(
        child: ConstrainedBox(
          key: const ValueKey('owner.frame'),
          constraints: const BoxConstraints(maxWidth: Sizes.phoneMax),
          child: child,
        ),
      ),
    ),
  );
}

abstract final class OwnerRoutes {
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const today = '/today';
  static const money = '/money';
  static const beds = '/beds';
  static const prices = '/prices';
  static const more = '/more';
  static const cash = '/more/cash';
  static const reports = '/more/reports';

  /// More → Shifts until v2 PR 9c; Cash took it over (it only redirects).
  static const shifts = '/more/shifts';
  static const audit = '/more/audit';
  static const staff = '/more/staff';
  static const password = '/more/password';
  static const refund = '/refund';

  static String refundFor(String id) =>
      Uri(path: refund, queryParameters: {'id': id}).toString();

  /// Cash with one entry open: [reviewKey] is `shift:<id>` or
  /// `drawer_event:<id>` (Today's "Shift short", "Cash review rejected").
  static String cashFor(String reviewKey) =>
      Uri(path: cash, queryParameters: {'open': reviewKey}).toString();

  /// The bottom bar's tabs, in order.
  static const tabs = [today, money, beds, prices, more];
}

@Riverpod(keepAlive: true)
GoRouter ownerRouter(Ref ref) {
  final session = ValueNotifier(ref.read(ownerSessionProvider));
  ref
    ..listen(ownerSessionProvider, (_, next) => session.value = next)
    ..onDispose(session.dispose);
  return GoRouter(
    initialLocation: OwnerRoutes.today,
    refreshListenable: session,
    redirect: (context, state) {
      final s = session.value;
      final at = state.matchedLocation;
      if (!s.hasValue && !s.hasError) {
        return at == OwnerRoutes.starting ? null : OwnerRoutes.starting;
      }
      if (s.value == null) {
        return at == OwnerRoutes.signIn ? null : OwnerRoutes.signIn;
      }
      if (at == OwnerRoutes.signIn || at == OwnerRoutes.starting) {
        return OwnerRoutes.today;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: OwnerRoutes.starting,
        builder: (_, _) => const Scaffold(body: OwnerLoading()),
      ),
      GoRoute(
        path: OwnerRoutes.signIn,
        builder: (_, _) => const OwnerSignInScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            OwnerShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(
            path: OwnerRoutes.today,
            builder: (_, _) => const OwnerTodayScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.refund,
            builder: (_, state) => OwnerRefundScreen(
              refundId: state.uri.queryParameters['id'] ?? '',
            ),
          ),
          GoRoute(
            path: OwnerRoutes.money,
            builder: (_, _) => const OwnerMoneyScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.beds,
            builder: (_, _) => const OwnerBedsScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.prices,
            builder: (_, _) => const OwnerPricesScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.more,
            builder: (_, _) => const OwnerMoreScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.reports,
            builder: (_, _) => const OwnerReportsScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.cash,
            builder: (_, state) =>
                OwnerCashScreen(open: state.uri.queryParameters['open']),
          ),
          GoRoute(
            path: OwnerRoutes.shifts,
            redirect: (_, _) => OwnerRoutes.cash,
          ),
          GoRoute(
            path: OwnerRoutes.audit,
            builder: (_, _) => const OwnerAuditScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.staff,
            builder: (_, _) => const OwnerStaffScreen(),
          ),
          GoRoute(
            path: OwnerRoutes.password,
            builder: (_, _) => const OwnerPasswordScreen(),
          ),
        ],
      ),
    ],
  );
}
