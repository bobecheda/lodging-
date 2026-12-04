import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart'
    show formatLongDate;
import 'package:lodging_pos/features/owner_app/presentation/owner_app.dart';
import 'package:lodging_pos/features/owner_app/presentation/owner_states.dart';
import 'package:lodging_pos/features/owner_app/presentation/owner_providers.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../helpers/fake_owner_cloud.dart';
import '../../../helpers/fixtures.dart' show tapKey, enterKey, testOwner;
import 'owner_app_test.dart'
    show pumpOwnerApp, phone, smallPhone, ownerLocation;

/// The phone's v2 frame, Today, Refund request and Sign in (PR 9a, brief
/// "Owner phone (PR 9)").
void main() {
  final now = nairobiInstant(2026, 10, 24, 9, 30); // Sat 24 Oct
  final colours = LodgingColors.light;
  late FixedClock clock;
  late FakeOwnerCloud cloud;

  setUp(() {
    clock = FixedClock(now);
    cloud = FakeOwnerCloud(serverNow: () => clock.now());
    seedOwnerLodging(cloud, now);
  });

  String text(WidgetTester tester, String key) {
    final finder = find.byKey(ValueKey(key));
    if (tester.widget(finder) case Text(:final data?)) return data;
    return [
      for (final t in tester.widgetList<Text>(
        find.descendant(of: finder, matching: find.byType(Text)),
      ))
        t.data,
    ].join(' ');
  }

  Future<void> signIn(WidgetTester tester) async {
    await enterKey(tester, 'ownerSignIn.email', testOwnerEmail);
    await enterKey(tester, 'ownerSignIn.password', testOwner.password);
    await tapKey(tester, 'ownerSignIn.submit');
  }

  /// No text under 12 px (icon glyphs aside).
  void expectNoTinyText(WidgetTester tester, String where) {
    for (final p in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      void check(InlineSpan span, double? inherited) {
        final size = span.style?.fontSize ?? inherited;
        final family = span.style?.fontFamily ?? '';
        if (span is TextSpan) {
          final words = span.text?.trim() ?? '';
          if (words.isNotEmpty &&
              !family.contains('Lucide') &&
              !family.contains('MaterialIcons')) {
            expect(
              size,
              greaterThanOrEqualTo(12),
              reason: '$where: "$words" is ${size}px',
            );
          }
          for (final c in span.children ?? const <InlineSpan>[]) {
            check(c, size);
          }
        }
      }

      check(p.text, null);
    }
  }

  Finder inToday(String key) => find.byKey(ValueKey(key));

  Future<void> scrollToday(WidgetTester tester, String key) =>
      tester.scrollUntilVisible(
        inToday(key),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('owner.today')),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  group('the frame', () {
    testWidgets('a light header: white with a line at the bottom, the '
        'wordmark and the long date, then one Meta line: freshness and the '
        'desk with its dot', (tester) async {
      await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      final header = tester.widget<Container>(
        find.byKey(const ValueKey('owner.header')),
      );
      final box = header.decoration! as BoxDecoration;
      expect(box.color, colours.white);
      expect((box.border! as Border).bottom.color, colours.line);
      expect(find.text('UB40'), findsOneWidget);
      expect(text(tester, 'owner.date'), formatLongDate(now));
      expect(text(tester, 'owner.updated'), 'Updated just now');
      expect(text(tester, 'owner.desk'), 'Desk online · 3 changes waiting');
      // One line: freshness and the desk side by side.
      expect(
        (tester.getCenter(find.byKey(const ValueKey('owner.updated'))).dy -
                tester.getCenter(find.byKey(const ValueKey('owner.desk'))).dy)
            .abs(),
        lessThan(2),
      );
      final dot = tester.widget<Container>(
        find.byKey(const ValueKey('owner.desk.dot')),
      );
      expect((dot.decoration! as BoxDecoration).color, colours.green);
    });

    testWidgets('a desk with a sync problem: "Desk · sync problem" in red '
        'text, the dot red', (tester) async {
      cloud.table('desk_status').single['problem'] = 'push refused';
      await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      expect(text(tester, 'owner.desk'), 'Desk · sync problem');
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('owner.desk')))
            .style!
            .color,
        colours.redText,
      );
      final dot = tester.widget<Container>(
        find.byKey(const ValueKey('owner.desk.dot')),
      );
      expect((dot.decoration! as BoxDecoration).color, colours.red);
    });

    testWidgets('the bottom bar: Lucide icons, labels always shown, 44 px '
        'targets', (tester) async {
      await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      for (final (key, icon, label) in [
        ('today', LucideIcons.house, 'Today'),
        ('money', LucideIcons.banknote, 'Money'),
        ('beds', LucideIcons.bedDouble, 'Beds'),
        ('prices', LucideIcons.tag, 'Prices'),
        ('more', LucideIcons.ellipsis, 'More'),
      ]) {
        final tab = find.byKey(ValueKey('owner.nav.$key'));
        expect(
          find.descendant(of: tab, matching: find.byIcon(icon)),
          findsOneWidget,
          reason: key,
        );
        expect(
          find.descendant(of: tab, matching: find.text(label)),
          findsOneWidget,
          reason: key,
        );
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(tab).width, greaterThanOrEqualTo(44));
      }
    });

    testWidgets('on a wide web window the content is at most 480 px, '
        'centred', (tester) async {
      await pumpOwnerApp(tester, cloud, clock, size: const Size(1200, 900));
      await signIn(tester);
      final frame = tester.getRect(find.byKey(const ValueKey('owner.frame')));
      expect(frame.width, 480);
      expect(frame.center.dx, 600);
    });
  });

  group('Today', () {
    testWidgets('in order: Needs you, Collected today (the hero), Beds now, '
        'Drawer should hold, This month', (tester) async {
      await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      expect(find.text('Needs you'), findsOneWidget);
      final tops = <double>[];
      for (final key in [
        'today.attention',
        'today.money',
        'today.beds',
        'today.drawer',
        'today.month',
      ]) {
        await scrollToday(tester, key);
        tops.add(tester.getTopLeft(inToday(key)).dy);
        if (tops.length > 1) {
          // Each card sits below the one before (scrolling moves them all
          // the same way, so compare against the one before it now).
          final before = [
            'today.attention',
            'today.money',
            'today.beds',
            'today.drawer',
          ][tops.length - 2];
          if (inToday(before).evaluate().isNotEmpty) {
            expect(
              tester.getTopLeft(inToday(before)).dy,
              lessThan(tops.last),
              reason: '$before above $key',
            );
          }
        }
      }
      // The drawer: the open shift's float, its one cash payment voided;
      // counted last at s-1's close, 06:30, by Desk.
      expect(text(tester, 'today.drawer.amount'), 'KES 1,000');
      expect(
        text(tester, 'today.drawer.lastCount'),
        startsWith('Last count today 06:30 · '),
      );
    });

    testWidgets('Needs you: a refund opens its request and a price opens '
        'Prices (with chevrons); a shift short and a rejected review have no '
        'chevron until More → Cash comes (9c), and do nothing', (tester) async {
      cloud.table('cash_reviews').add({
        'id': 'cr-1',
        'target_type': 'shift',
        'target_id': 's-2',
        'decision': 'rejected',
        'reason': 'Count it again with me',
        'decided_by': 'u-sup',
        'decided_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
      });
      final app = await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      Finder chevron(String key) => find.descendant(
        of: inToday(key),
        matching: find.byIcon(LucideIcons.chevronRight),
      );
      expect(chevron('today.attention.refund.rf-1'), findsOneWidget);
      expect(chevron('today.attention.price.pr-1'), findsOneWidget);
      for (final key in [
        'today.attention.short.s-1',
        'today.attention.rejected.s-2',
      ]) {
        await scrollToday(tester, key);
        expect(chevron(key), findsNothing, reason: key);
        await tester.tap(inToday(key));
        await tester.pumpAndSettle();
        expect(ownerLocation(app), OwnerRoutes.today, reason: key);
      }
      await scrollToday(tester, 'today.attention.price.pr-1');
      await tapKey(tester, 'today.attention.price.pr-1');
      expect(ownerLocation(app), OwnerRoutes.prices);
      await tapKey(tester, 'owner.nav.today');
      await scrollToday(tester, 'today.attention.refund.rf-1');
      await tapKey(tester, 'today.attention.refund.rf-1');
      expect(ownerLocation(app), OwnerRoutes.refund);
    });
  });

  group('states: no raw errors', () {
    testWidgets('a failure that isn’t the network: "Today couldn’t be '
        'loaded." and Try again, never the error text', (tester) async {
      cloud.stored = FakeOwnerCloud.owner;
      cloud.refuseWith = 'PGRST301 JWT expired at 2026-10-24';
      await pumpOwnerApp(tester, cloud, clock);
      expect(text(tester, 'owner.today.problem'), 'Today couldn’t be loaded.');
      expect(find.textContaining('PGRST301'), findsNothing);
      cloud.refuseWith = null;
      await tapKey(tester, 'owner.today.retry');
      expect(find.byKey(const ValueKey('today.money')), findsOneWidget);
    });

    testWidgets('the refund request: "The refund couldn’t be loaded.", '
        'never the error text; Try again loads it', (tester) async {
      final app = await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      cloud.refuseWith = 'PGRST116 JSON object requested, multiple rows';
      await scrollToday(tester, 'today.attention.refund.rf-1');
      await tapKey(tester, 'today.attention.refund.rf-1');
      expect(ownerLocation(app), OwnerRoutes.refund);
      expect(
        text(tester, 'owner.refund.problem'),
        'The refund couldn’t be loaded.',
      );
      expect(find.textContaining('PGRST116'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      cloud.refuseWith = null;
      await tapKey(tester, 'owner.refund.retry');
      expect(find.byKey(const ValueKey('refund.approve')), findsOneWidget);
    });

    testWidgets('offline before anything loaded: the title and "No '
        'internet."', (tester) async {
      cloud.stored = FakeOwnerCloud.owner;
      cloud.offline = true;
      await pumpOwnerApp(tester, cloud, clock);
      expect(text(tester, 'owner.today.problem'), 'Today couldn’t be loaded.');
      expect(text(tester, 'owner.today.offline'), 'No internet.');
      // Nothing loaded, so no lodging name: no "[LODGING NAME]" either.
      expect(find.byKey(const ValueKey('owner.wordmark')), findsNothing);
      expect(find.textContaining('LODGING NAME'), findsNothing);
      expect(find.textContaining('no network'), findsNothing);
      expect(find.byKey(const ValueKey('owner.today.retry')), findsOneWidget);
    });

    testWidgets('offline after a load: the figures stay, with "No internet. '
        'Showing what was loaded at 09:30."', (tester) async {
      final app = await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      cloud.offline = true;
      clock.advance(const Duration(minutes: 5));
      await app.read(ownerTodayDataProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(
        text(tester, 'owner.today.offline'),
        'No internet. Showing what was loaded at 09:30.',
      );
      expect(text(tester, 'today.money.total'), 'KES 1,400');
      // Said once: no offline pill in the header, the desk line stays.
      expect(find.byKey(const ValueKey('owner.updated')), findsNothing);
      expect(find.textContaining('Offline'), findsNothing);
      expect(find.byKey(const ValueKey('owner.desk')), findsOneWidget);
    });

    testWidgets('loading: nothing for 300 ms, then a skeleton shaped like '
        'the cards, never a spinner', (tester) async {
      cloud.stored = FakeOwnerCloud.owner;
      cloud.delay = const Duration(seconds: 2);
      tester.view
        ..physicalSize = phone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        retry: ownerNoRetry,
        overrides: [
          ownerCloudProvider.overrideWithValue(cloud),
          clockProvider.overrideWithValue(clock),
          ownerRefreshIntervalProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const OwnerApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('owner.skeleton')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('owner.skeleton')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('owner.skeleton')), findsNothing);
      expect(find.byKey(const ValueKey('today.money')), findsOneWidget);
    });
  });

  group('session ended by the cloud', () {
    testWidgets('back to Sign in with "You were signed out. Sign in '
        'again."; Sign out yourself says nothing', (tester) async {
      final app = await pumpOwnerApp(tester, cloud, clock);
      await signIn(tester);
      cloud.endSession();
      await app.read(ownerTodayDataProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(ownerLocation(app), OwnerRoutes.signIn);
      expect(
        text(tester, 'ownerSignIn.ended'),
        'You were signed out. Sign in again.',
      );
      await signIn(tester);
      expect(ownerLocation(app), OwnerRoutes.today);
      app.read(ownerSessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(ownerLocation(app), OwnerRoutes.signIn);
      expect(find.byKey(const ValueKey('ownerSignIn.ended')), findsNothing);
    });

    testWidgets('Sign in: no explanatory lines (training covers them)', (
      tester,
    ) async {
      await pumpOwnerApp(tester, cloud, clock);
      expect(
        find.text('Your email and the password you use at the desk.'),
        findsNothing,
      );
      expect(find.textContaining('Forgot your password'), findsNothing);
    });
  });

  group('fits a phone, text ×1 and ×1.5, nothing under 12 px', () {
    for (final size in [smallPhone, phone]) {
      for (final scale in [1.0, 1.5]) {
        final label = '${size.width.toInt()}×${size.height.toInt()} ×$scale';
        testWidgets('$label: Sign in, Today, the refund request', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpOwnerApp(tester, cloud, clock, size: size);
          expectNoTinyText(tester, '$label sign in');
          await signIn(tester);
          for (final key in [
            'today.attention',
            'today.money',
            'today.beds',
            'today.drawer',
            'today.month',
          ]) {
            await scrollToday(tester, key);
            expectNoTinyText(tester, '$label $key');
          }
          await tester.drag(
            find.byKey(const ValueKey('owner.today')),
            const Offset(0, 4000),
          );
          await tester.pumpAndSettle();
          await tapKey(tester, 'today.attention.refund.rf-1');
          expectNoTinyText(tester, '$label refund');
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
