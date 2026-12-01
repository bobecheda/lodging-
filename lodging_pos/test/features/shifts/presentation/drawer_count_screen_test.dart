import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/features/auth/presentation/idle_lock.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/auth/session.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/drawer_repository.dart';

import '../../../helpers/fixtures.dart';

/// The drawer's counts as focused flows (v2 PR 7b; brief "Cash (PR 7)",
/// decisions 5, 6 and 9): Count drawer, Collect cash, Starting cash.
void main() {
  late TestEnv env;

  setUp(() {
    env = TestEnv();
    env.clock.set(nairobiInstant(2026, 11, 16, 8));
  });
  tearDown(() => env.close());

  String title(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('flow.title'))).data!;

  /// No amount on screen: the "KES" label of an input is fine, a figure is
  /// not ("KES 2,700"), nor the drawer's expected 2,700 or its gap.
  void expectNoFigure(WidgetTester tester, String step) {
    expect(
      find.textContaining(RegExp(r'KES\s?\d')),
      findsNothing,
      reason: step,
    );
    for (final figure in ['2,700', '2700', 'Short', 'Over', 'short', 'over']) {
      expect(
        find.textContaining(figure),
        findsNothing,
        reason: '$step $figure',
      );
    }
  }

  /// Back is there: the top-left button (Esc goes back too).
  void expectBack(String step) => expect(
    find.byKey(const ValueKey('flow.back')),
    findsOneWidget,
    reason: step,
  );

  /// No way out: no top-left button, and Esc does nothing.
  Future<void> expectNoWayOut(
    WidgetTester tester,
    ProviderContainer app,
    String step,
  ) async {
    expect(find.byKey(const ValueKey('flow.back')), findsNothing, reason: step);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(locationOf(app), Routes.drawerCount, reason: '$step: Esc');
  }

  group('with Mary on shift (the drawer should hold 2,700)', () {
    late UserAccount supervisor;
    late UserAccount mary;

    setUp(() async {
      supervisor = await env.createFirstSupervisor(testSetup);
      mary = await env.addReceptionist('mary');
      await env.openShift(mary, startingCash: 2000);
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '4',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: null,
        ),
      );
      env.clock.set(nairobiInstant(2026, 11, 16, 9));
      await env.checkIn(room.beds.single.id, by: mary);
      env.clock.set(nairobiInstant(2026, 11, 16, 12));
    });

    Future<ProviderContainer> openCount(
      WidgetTester tester, {
      String kind = 'check',
      String user = 'supervisor',
      String password = 'super-pass',
    }) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, user, password);
      await tapNav(tester, Routes.cash);
      await tapKey(tester, kind == 'collect' ? 'cash.collect' : 'cash.check');
      return app;
    }

    Future<void> cosign(WidgetTester tester) async {
      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
    }

    Future<void> count(WidgetTester tester, String amount) async {
      await enterKey(tester, 'drawer.count', amount);
      await tapKey(tester, 'drawer.submit');
    }

    testWidgets('a check: Mary confirms (a wrong password is refused); the '
        'count is blind, one recount, a reason; Back and Esc only before '
        'counting and at the end; no figure ever shows', (tester) async {
      final app = await openCount(tester);
      expect(locationOf(app), Routes.drawerCount);
      expect(title(tester), 'Count drawer');
      expect(find.text('Desk MARY'), findsOneWidget);
      expect(find.text('Desk’s password'), findsOneWidget);
      expect(find.text('They type it themselves.'), findsOneWidget);
      expect(find.text('Confirm Desk is here'), findsOneWidget);
      expectBack('who is here');
      expectNoFigure(tester, 'who is here');

      await enterKey(tester, 'drawer.password', testOwner.password);
      await tapKey(tester, 'drawer.cosign');
      expect(find.text('That password isn’t right.'), findsOneWidget);
      expect(await env.auditFor('drawer.cosign_failed'), hasLength(1));

      await cosign(tester);
      expect(find.byKey(const ValueKey('drawer.count')), findsOneWidget);
      await expectNoWayOut(tester, app, 'count');
      expectNoFigure(tester, 'count');

      await count(tester, '2600');
      expect(
        find.text('Doesn’t match. Count all the cash again.'),
        findsOneWidget,
      );
      expect(find.text('Submit the recount'), findsOneWidget);
      await expectNoWayOut(tester, app, 'recount');
      expectNoFigure(tester, 'recount');

      await count(tester, '2650');
      expect(find.text('Still doesn’t match. Say why.'), findsOneWidget);
      expect(find.byKey(const ValueKey('drawer.count')), findsNothing);
      await expectNoWayOut(tester, app, 'reason');
      expectNoFigure(tester, 'reason');
      expect(find.text('At most 200 characters'), findsOneWidget);
      expect(find.text('0/200'), findsOneWidget);
      await tapKey(tester, 'drawer.reasonSave');
      expect(find.text('Say why the count may be different.'), findsOneWidget);
      await enterKey(tester, 'drawer.reason', 'x' * 201);
      await tester.pump();
      expect(find.text('201/200'), findsOneWidget);
      await tapKey(tester, 'drawer.reasonSave');
      expect(find.text('Use at most 200 characters.'), findsOneWidget);
      await enterKey(tester, 'drawer.reason', 'Too much change given');
      await tester.pump();
      expect(find.text('21/200'), findsOneWidget);
      await tapKey(tester, 'drawer.reasonSave');

      expect(find.text('Counted'), findsOneWidget);
      expect(find.byKey(const ValueKey('drawer.showWeek')), findsNothing);
      expectBack('done');
      expectNoFigure(tester, 'done');
      final row = (await env.db.select(env.db.drawerEvents).get()).last;
      expect(
        (row.kind, row.firstCount, row.counted, row.needsReview),
        ('check', 2600, 2650, true),
      );
      // Esc on done goes back to Cash.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(locationOf(app), Routes.cash);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back and Esc on "Who is here" go back to Cash', (
      tester,
    ) async {
      final app = await openCount(tester);
      await tapKey(tester, 'flow.back');
      expect(locationOf(app), Routes.cash);
      await tapKey(tester, 'cash.check');
      expect(locationOf(app), Routes.drawerCount);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(locationOf(app), Routes.cash);
      // Only the starting cash: nothing was counted.
      expect(await env.db.select(env.db.drawerEvents).get(), hasLength(1));
    });

    testWidgets('with Mary on shift, she is the one: no picker', (
      tester,
    ) async {
      await openCount(tester);
      expect(find.byKey(const ValueKey('drawer.presentPick')), findsNothing);
      expect(find.byKey(const ValueKey('drawer.present')), findsOneWidget);
    });

    testWidgets('a collection: counted, then taken away; "Collected"; the '
        'week’s figures only behind the button', (tester) async {
      final app = await openCount(
        tester,
        kind: 'collect',
        user: 'owner',
        password: 'owner-pass',
      );
      expect(title(tester), 'Collect cash');
      await cosign(tester);
      expectNoFigure(tester, 'count');
      await count(tester, '2,700');
      expect(find.byKey(const ValueKey('drawer.removed')), findsOneWidget);
      expect(find.text('No more than you counted'), findsOneWidget);
      await expectNoWayOut(tester, app, 'taken away');
      expectNoFigure(tester, 'taken away');

      await tapKey(tester, 'drawer.removedSave');
      expect(find.text('Enter the cash taken away.'), findsOneWidget);
      await enterKey(tester, 'drawer.removed', '2,701');
      await tapKey(tester, 'drawer.removedSave');
      expect(
        find.text('You can’t take away more than you counted.'),
        findsOneWidget,
      );
      await enterKey(tester, 'drawer.removed', '2,500');
      await tapKey(tester, 'drawer.removedSave');
      expect(find.text('Collected'), findsOneWidget);
      expectNoFigure(tester, 'done');
      expect(await env.auditFor('drawer.collect'), hasLength(1));

      await tapKey(tester, 'drawer.showWeek');
      expect(find.byKey(const ValueKey('drawer.week')), findsOneWidget);
      expect(find.text('KES 200'), findsOneWidget); // left in the drawer
      expect(tester.takeException(), isNull);
    });

    group('interrupted after a missed first count (decision 6)', () {
      /// The counter left after one miss (or two, with [recount]): what is
      /// on the record, as after a crash, before the app starts again.
      Future<void> missBefore({int? recount}) async {
        final drawer = DrawerRepository(
          env.db,
          env.audit,
          env.hasher,
          env.clock,
        );
        final token = await drawer.cosign(
          supervisor,
          presentUserId: mary.id,
          password: 'desk-pass',
        );
        await drawer.submitCount(supervisor, token, 2600);
        if (recount != null) {
          await drawer.submitCount(supervisor, token, recount);
        }
      }

      testWidgets('auto-lock: signing in again resumes at the recount', (
        tester,
      ) async {
        final app = await openCount(tester);
        await cosign(tester);
        await count(tester, '2600');
        expect(find.byKey(const ValueKey('drawer.countAgain')), findsOneWidget);

        env.clock.advance(const Duration(minutes: 30));
        await app.read(idleLockProvider.notifier).check();
        await tester.pumpAndSettle();
        expect(locationOf(app), Routes.login);

        await signInAs(tester, 'supervisor', 'super-pass');
        await tapNav(tester, Routes.cash);
        await tapKey(tester, 'cash.check');
        await cosign(tester);
        expect(find.byKey(const ValueKey('drawer.countAgain')), findsOneWidget);
        expect(find.text('Submit the recount'), findsOneWidget);
        await count(tester, '2700');
        expect(find.text('Counted'), findsOneWidget);
        final row = (await env.db.select(env.db.drawerEvents).get()).last;
        expect(
          (row.firstCount, row.counted, row.needsReview),
          (2600, 2700, false),
        );
      });

      testWidgets('sign-out: anyone counting next resumes at the recount', (
        tester,
      ) async {
        final app = await openCount(tester);
        await cosign(tester);
        await count(tester, '2600');
        app.read(sessionProvider.notifier).signOut();
        await tester.pumpAndSettle();
        expect(locationOf(app), Routes.login);
        await signInAs(tester, 'owner', 'owner-pass');
        await tapNav(tester, Routes.cash);
        await tapKey(tester, 'cash.check');
        await cosign(tester);
        expect(find.byKey(const ValueKey('drawer.countAgain')), findsOneWidget);
      });

      testWidgets('app restart: the new app resumes at the recount', (
        tester,
      ) async {
        await missBefore();
        await openCount(tester);
        await cosign(tester);
        expect(find.byKey(const ValueKey('drawer.countAgain')), findsOneWidget);
        expectNoFigure(tester, 'resumed recount');
      });

      testWidgets('a missed recount resumes at the reason', (tester) async {
        await missBefore(recount: 2650);
        await openCount(tester);
        await cosign(tester);
        expect(
          find.byKey(const ValueKey('drawer.reasonNeeded')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('drawer.count')), findsNothing);
        await enterKey(tester, 'drawer.reason', 'Change from my pocket');
        await tapKey(tester, 'drawer.reasonSave');
        expect(find.text('Counted'), findsOneWidget);
        final row = (await env.db.select(env.db.drawerEvents).get()).last;
        expect(
          (row.firstCount, row.counted, row.needsReview),
          (2600, 2650, true),
        );
      });

      testWidgets('a fresh first count after a miss is never possible: even a '
          'collection resumes at the recount', (tester) async {
        await missBefore();
        await openCount(
          tester,
          kind: 'collect',
          user: 'owner',
          password: 'owner-pass',
        );
        await cosign(tester);
        expect(find.byKey(const ValueKey('drawer.countAgain')), findsOneWidget);
        expect(find.text('Submit the count'), findsNothing);
      });
    });

    testWidgets('a receptionist has no way in', (tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'mary', 'desk-pass');
      await tapKey(tester, 'shift.continue');
      for (final route in [
        Routes.cash,
        Routes.drawerCountFor('check'),
        Routes.drawerCountFor('collect'),
        Routes.drawerCountFor('start'),
      ]) {
        app.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        expect(locationOf(app), Routes.home, reason: route);
      }
    });
  });

  group('the starting cash (decision 5)', () {
    late UserAccount supervisor;

    setUp(() async {
      supervisor = await env.createFirstSupervisor(testSetup);
    });

    Future<ProviderContainer> openStart(WidgetTester tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.cash);
      await tapKey(tester, 'cash.countStart');
      return app;
    }

    testWidgets('with receptionists: only active receptionists are offered; '
        'she confirms; one count; she is in the audit entry and in History', (
      tester,
    ) async {
      final mary = await env.addReceptionist('mary');
      await env.addReceptionist('tom', isActive: false);
      await env.addSupervisor('ann');
      final app = await openStart(tester);
      expect(locationOf(app), Routes.drawerCount);
      expect(title(tester), 'Starting cash');
      expect(find.byKey(const ValueKey('drawer.startHelp')), findsOneWidget);
      expectBack('who is here');

      await tapKey(tester, 'drawer.cosign');
      expect(find.text('Choose who is at the desk.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('drawer.presentPick')));
      await tester.pumpAndSettle();
      expect(find.text('Desk MARY'), findsWidgets);
      expect(find.text('Desk TOM'), findsNothing);
      expect(find.text('Supervisor ANN'), findsNothing);
      expect(find.text('Grace Supervisor'), findsNothing);
      await tester.tap(find.text('Desk MARY').last);
      await tester.pumpAndSettle();

      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
      expect(find.byKey(const ValueKey('drawer.count')), findsOneWidget);
      await expectNoWayOut(tester, app, 'count');
      await enterKey(tester, 'drawer.count', '2,000');
      await tapKey(tester, 'drawer.submit');
      // One count: no recount, no banner.
      expect(find.byKey(const ValueKey('drawer.countAgain')), findsNothing);
      expect(find.text('Counted'), findsOneWidget);

      final audit = (await env.auditFor('drawer.start')).single;
      expect((jsonDecode(audit.afterJson) as Map)['cosigned_by'], mary.id);
      await tapKey(tester, 'drawer.back');
      final start = await env.db.select(env.db.drawerEvents).getSingle();
      await tapKey(tester, 'cash.row.start.${start.id}');
      final detail = find.byKey(ValueKey('cash.row.start.${start.id}.detail'));
      for (final t in ['Present', 'Desk MARY']) {
        expect(
          find.descendant(of: detail, matching: find.text(t)),
          findsOneWidget,
          reason: t,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('no receptionist yet: the step is skipped', (tester) async {
      final app = await openStart(tester);
      expect(find.byKey(const ValueKey('drawer.password')), findsNothing);
      expect(find.byKey(const ValueKey('drawer.count')), findsOneWidget);
      expect(find.byKey(const ValueKey('drawer.startHelp')), findsOneWidget);
      await tapKey(tester, 'drawer.submit');
      expect(find.text('Enter the cash you counted.'), findsOneWidget);
      await enterKey(tester, 'drawer.count', '1,500');
      await tapKey(tester, 'drawer.submit');
      expect(find.text('Counted'), findsOneWidget);
      final start = await env.db.select(env.db.drawerEvents).getSingle();
      expect(
        (start.kind, start.counted, start.countedBy),
        ('start', 1500, supervisor.id),
      );
      final audit = (await env.auditFor('drawer.start')).single;
      expect(jsonDecode(audit.afterJson), isNot(contains('cosigned_by')));
      await tapKey(tester, 'drawer.back');
      expect(locationOf(app), Routes.cash);
    });

    testWidgets('a second attempt: "The starting cash is already counted."', (
      tester,
    ) async {
      await env.startDrawer(counted: 1000, by: supervisor);
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'supervisor', 'super-pass');
      app.read(routerProvider).go(Routes.drawerCountFor('start'));
      await tester.pumpAndSettle();
      expect(
        find.text('The starting cash is already counted.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('drawer.count')), findsNothing);
      await tapKey(tester, 'drawer.back');
      expect(locationOf(app), Routes.cash);
      expect(await env.db.select(env.db.drawerEvents).get(), hasLength(1));
    });
  });
}
