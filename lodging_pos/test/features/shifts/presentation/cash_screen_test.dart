import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/core/sync/sync_providers.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/cash_reviews_repository.dart';
import 'package:lodging_pos/features/shifts/domain/cash_review.dart';
import 'package:lodging_pos/features/shifts/presentation/shift_providers.dart';

import '../../../helpers/fixtures.dart';

String text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

/// The number in a count badge.
String countIn(WidgetTester tester, String key) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// A reviews repository whose decision the cloud refuses (decided on the
/// phone first).
class _RefusingReviews extends CashReviewsRepository {
  _RefusingReviews(super.db, super.audit);

  @override
  Future<void> decide(
    UserAccount user,
    ReviewTargetKind kind,
    String id, {
    required bool approve,
    String? reason,
  }) async => throw const CashReviewProblem(
    'Already decided by Amina Owner · Tue 17 Nov, 09:00 (approved).',
  );
}

void main() {
  late TestEnv env;

  setUp(() async {
    env = TestEnv();
    env.clock.set(nairobiInstant(2026, 11, 16, 8));
  });
  tearDown(() => env.close());

  group('before the first count', () {
    setUp(() async {
      await env.createFirstSupervisor(testSetup);
      await env.addReceptionist('mary');
    });

    testWidgets('the first day: the receptionist can’t open a shift until the '
        'starting cash is counted, and never types a float', (tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'mary', 'desk-pass');
      expect(locationOf(app), Routes.shift);
      expect(find.byKey(const ValueKey('shift.float')), findsNothing);
      expect(
        find.byKey(const ValueKey('shift.noStartingCash')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shift.countStart')), findsNothing);
      await tapKey(tester, 'shift.submit'); // disabled
      expect(await env.db.select(env.db.shifts).get(), isEmpty);
    });

    testWidgets('the hero offers only "Count the starting cash"; the count '
        'is saved once and the chain starts with it', (tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.cash);
      expect(text(tester, 'cash.now'), 'Not counted yet');
      expect(find.byKey(const ValueKey('cash.check')), findsNothing);
      expect(find.byKey(const ValueKey('cash.collect')), findsNothing);
      expect(
        find.text('Nothing yet. The chain starts with the starting cash.'),
        findsOneWidget,
      );
      // No page title or explanation line (brief, Dropped).
      expect(find.textContaining('running ledger'), findsNothing);

      // The starting cash is a focused flow (v2 PR 7b): Mary confirms,
      // one count, then back to Cash.
      await tapKey(tester, 'cash.countStart');
      expect(locationOf(app), Routes.drawerCount);
      await tester.tap(find.byKey(const ValueKey('drawer.presentPick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desk MARY').last);
      await tester.pumpAndSettle();
      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
      await enterKey(tester, 'drawer.count', '2,000');
      await tapKey(tester, 'drawer.submit');
      await tapKey(tester, 'drawer.back');
      expect(locationOf(app), Routes.cash);

      expect(find.byKey(const ValueKey('cash.countStart')), findsNothing);
      expect(text(tester, 'cash.now'), 'KES 2,000');
      expect(find.byKey(const ValueKey('cash.check')), findsOneWidget);
      expect(find.byKey(const ValueKey('cash.collect')), findsOneWidget);
      final start = await env.db.select(env.db.drawerEvents).getSingle();
      expect((start.kind, start.counted), ('start', 2000));
      expect(text(tester, 'cash.row.start.${start.id}.result'), 'KES 2,000');
      expect(await env.auditFor('drawer.start'), hasLength(1));
      expect(tester.takeException(), isNull);
    });
  });

  group('the page', () {
    late UserAccount supervisor;
    late UserAccount mary;
    late String maryShift;
    late String graceShift;
    late String openShift;
    late String bedId;

    setUp(() async {
      supervisor = await env.createFirstSupervisor(testSetup);
      mary = await env.addReceptionist('mary');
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
      bedId = room.beds.single.id;
      // Mary closes short and needs review; then the supervisor's own
      // shift closes short too; then Mary is on shift again with KES 700.
      maryShift = (await env.openShift(mary, startingCash: 2000)).id;
      env.clock.set(nairobiInstant(2026, 11, 16, 9));
      await env.checkIn(bedId, by: mary);
      env.clock.set(nairobiInstant(2026, 11, 16, 20));
      await env.closeShiftWith(
        mary,
        maryShift,
        firstCount: 2600,
        reason: 'Change',
      );
      env.clock.set(nairobiInstant(2026, 11, 17, 8));
      graceShift = (await env.openShift(supervisor)).id;
      env.clock.set(nairobiInstant(2026, 11, 17, 9));
      await env.closeShiftWith(
        supervisor,
        graceShift,
        firstCount: 0,
        reason: 'x',
      );
      env.clock.set(nairobiInstant(2026, 11, 18, 8));
      openShift = (await env.openShift(mary)).id;
      env.clock.set(nairobiInstant(2026, 11, 18, 10));
    });

    Future<void> openCash(
      WidgetTester tester, {
      String user = 'supervisor',
      String password = 'super-pass',
      List<Override> overrides = const [],
    }) async {
      await pumpDeskApp(tester, env, extraOverrides: overrides);
      await signInAs(tester, user, password);
      await tapNav(tester, Routes.cash);
    }

    testWidgets('To review: oldest first, Approve on the item; one the '
        'supervisor is named in says why not', (tester) async {
      await openCash(tester);
      expect(countIn(tester, 'cash.toReview.count'), '2');
      final cards = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('review.card.'),
      );
      expect(
        [
          for (final e in cards.evaluate())
            (e.widget.key! as ValueKey<String>).value,
        ],
        ['review.card.shift:$maryShift', 'review.card.shift:$graceShift'],
      );
      expect(find.text('Shift close · Desk'), findsOneWidget);
      expect(text(tester, 'review.gap.shift.$maryShift'), 'Short KES 100');
      expect(find.text('“Change”'), findsOneWidget);
      expect(
        text(tester, 'review.blocked.shift.$graceShift'),
        'You’re named in this — someone else decides.',
      );
      expect(
        find.byKey(ValueKey('review.approve.shift.$graceShift')),
        findsNothing,
      );

      await tapKey(tester, 'review.approve.shift.$maryShift');
      expect(
        find.byKey(ValueKey('review.card.shift:$maryShift')),
        findsNothing,
      );
      expect(countIn(tester, 'cash.toReview.count'), '1');
      expect(
        text(tester, 'cash.row.close.$maryShift.decision'),
        'Approved by Grace',
      );
      expect(await env.auditFor('shift.review_approve'), hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reject asks why (at most 200 characters), then the owner '
        'sees it in History', (tester) async {
      await openCash(tester, user: 'owner', password: 'owner-pass');
      await tapKey(tester, 'review.reject.shift.$graceShift');
      await tapKey(tester, 'review.reason.reject');
      expect(find.text('Say why you reject it.'), findsOneWidget);
      await enterKey(tester, 'review.reason', 'x' * 201);
      await tapKey(tester, 'review.reason.reject');
      expect(find.text('Use at most 200 characters.'), findsOneWidget);
      await enterKey(tester, 'review.reason', 'Count it with me tomorrow');
      await tapKey(tester, 'review.reason.reject');
      expect(
        text(tester, 'cash.row.close.$graceShift.decision'),
        'Rejected by Amina: Count it with me tomorrow',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a connected desk that is offline: buttons off, "Needs '
        'internet" (decision 7)', (tester) async {
      await openCash(
        tester,
        overrides: [
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(const SyncStatus(phase: SyncPhase.offline)),
          ),
        ],
      );
      expect(
        find.byKey(ValueKey('review.offline.shift.$maryShift')),
        findsOneWidget,
      );
      await tapKey(tester, 'review.approve.shift.$maryShift'); // disabled
      expect(await env.db.select(env.db.cashReviews).get(), isEmpty);
      expect(
        find.byKey(ValueKey('review.card.shift:$maryShift')),
        findsOneWidget,
      );
    });

    testWidgets('a desk with no cloud decides locally: no "Needs internet"', (
      tester,
    ) async {
      await openCash(tester);
      expect(
        find.byKey(ValueKey('review.offline.shift.$maryShift')),
        findsNothing,
      );
    });

    testWidgets('a refused Approve shows why in red on the card, which '
        'stays and is read again (decision 9)', (tester) async {
      await openCash(
        tester,
        overrides: [
          cashReviewsRepositoryProvider.overrideWith(
            (ref) => _RefusingReviews(env.db, env.audit),
          ),
        ],
      );
      await tapKey(tester, 'review.approve.shift.$maryShift');
      expect(
        text(tester, 'review.error.shift.$maryShift'),
        'Already decided by Amina Owner · Tue 17 Nov, 09:00 (approved).',
      );
      expect(
        find.byKey(ValueKey('review.card.shift:$maryShift')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('On shift: who, since when, float and takings; the '
        'supervisor may close it', (tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.cash);
      expect(find.byKey(const ValueKey('cash.onShift')), findsOneWidget);
      expect(find.text('since Wed 18 Nov 08:00'), findsOneWidget);
      // The float is the last count: Grace's close counted 0.
      expect(text(tester, 'cash.onShift.float'), 'KES 0');
      expect(text(tester, 'cash.onShift.cash'), 'KES 0');
      expect(text(tester, 'cash.onShift.mpesa'), 'KES 0');
      await tapKey(tester, 'cash.onShift.close');
      expect(locationOf(app), Routes.closeShift);
      expect(
        app
            .read(routerProvider)
            .routerDelegate
            .currentConfiguration
            .uri
            .queryParameters['shift'],
        openShift,
      );
    });

    testWidgets('the owner never gets "Close this shift"', (tester) async {
      await openCash(tester, user: 'owner', password: 'owner-pass');
      expect(find.byKey(const ValueKey('cash.onShift')), findsOneWidget);
      expect(find.byKey(const ValueKey('cash.onShift.close')), findsNothing);
    });

    testWidgets('History: newest first, a close expands to everything Shifts '
        'showed; tap again or Esc collapses', (tester) async {
      await openCash(tester);
      expect(text(tester, 'cash.row.close.$maryShift.result'), 'Short KES 100');
      expect(
        find.byKey(ValueKey('cash.row.close.$maryShift.needsReview')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('cash.row.close.$maryShift.detail')),
        findsNothing,
      );
      await tapKey(tester, 'cash.row.close.$maryShift');
      expect(
        find.byKey(ValueKey('cash.row.close.$maryShift.detail')),
        findsOneWidget,
      );
      expect(find.text('KES 2,700'), findsWidgets); // expected
      for (final label in ['Expected', 'Counted', 'Cash taken', 'Reason']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('cash.row.close.$maryShift.detail')),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('cash.row.close.$maryShift.detail')),
        findsNothing,
      );
      await tapKey(tester, 'cash.row.close.$maryShift');
      await tapKey(tester, 'cash.row.close.$maryShift');
      expect(
        find.byKey(ValueKey('cash.row.close.$maryShift.detail')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('History chips (decision 8)', (tester) async {
      await openCash(tester);
      expect(find.byKey(ValueKey('cash.row.open.$openShift')), findsOneWidget);
      await tapKey(tester, 'cash.chip.closes');
      expect(find.byKey(ValueKey('cash.row.open.$openShift')), findsNothing);
      expect(find.byKey(ValueKey('cash.row.close.$maryShift')), findsOneWidget);
      expect(
        find.byKey(ValueKey('cash.row.close.$graceShift')),
        findsOneWidget,
      );
      await tapKey(tester, 'cash.chip.checks');
      expect(find.byKey(const ValueKey('cash.history.empty')), findsOneWidget);
      await tapKey(tester, 'cash.chip.needsReview');
      expect(find.byKey(ValueKey('cash.row.close.$maryShift')), findsOneWidget);
      expect(find.byKey(ValueKey('cash.row.open.$maryShift')), findsNothing);
      await tapKey(tester, 'cash.chip.all');
      expect(find.byKey(ValueKey('cash.row.open.$maryShift')), findsOneWidget);
    });

    testWidgets('/shifts goes to Cash; no Shifts tab', (tester) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'supervisor', 'super-pass');
      app.read(routerProvider).go(Routes.shifts);
      await tester.pumpAndSettle();
      expect(locationOf(app), Routes.cash);
      expect(find.byKey(const ValueKey('nav.${Routes.shifts}')), findsNothing);
      await tapNav(tester, Routes.receipts);
      expect(locationOf(app), Routes.receipts);
      expect(find.byKey(const ValueKey('nav.${Routes.shifts}')), findsNothing);
    });

    testWidgets('a receptionist never reaches Cash or /shifts, nor a figure', (
      tester,
    ) async {
      final app = await pumpDeskApp(tester, env);
      await signInAs(tester, 'mary', 'desk-pass');
      await tapKey(tester, 'shift.continue');
      for (final route in [Routes.cash, Routes.shifts]) {
        expect(find.byKey(ValueKey('nav.$route')), findsNothing);
        app.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        expect(locationOf(app), Routes.home, reason: route);
      }
      expect(app.read(cashPageProvider).value?.chain ?? const [], isEmpty);
      expect(await app.read(onShiftProvider.future), isNull);
    });
  });

  testWidgets('History pages: 30 rows, then Show older', (tester) async {
    final supervisor = await env.createFirstSupervisor(testSetup);
    final mary = await env.addReceptionist('mary');
    await env.startDrawer(counted: 0, by: supervisor);
    // 16 shifts: 32 rows and the starting cash.
    for (var i = 0; i < 16; i++) {
      env.clock.advance(const Duration(hours: 1));
      final s = await env.openShift(mary);
      env.clock.advance(const Duration(hours: 1));
      await env.closeShiftWith(mary, s.id, firstCount: 0);
    }
    await pumpDeskApp(tester, env);
    await signInAs(tester, 'supervisor', 'super-pass');
    await tapNav(tester, Routes.cash);
    final rows = find.byWidgetPredicate(
      (w) =>
          w is InkWell &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('cash.row.'),
    );
    expect(rows, findsNWidgets(30));
    await tapKey(tester, 'cash.showOlder');
    expect(rows, findsNWidgets(33));
    expect(find.byKey(const ValueKey('cash.showOlder')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
