import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/app/widgets/focus_ring.dart';

import '../../helpers/fixtures.dart';

/// The desk's bar in light blue (brief, "Bars in light blue", 7 Dec 2026):
/// the floating bar in marine-tint with a field-border line, the active tab
/// a solid marine pill that slides, no underline, the status, user and Lock
/// on white chips, and the narrow drawer's head and active row.
void main() {
  const c = LodgingColors.light;
  late TestEnv env;

  setUp(() => env = TestEnv());
  tearDown(() => env.close());

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    await pumpDeskApp(tester, env);
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> receptionistIn(
    WidgetTester tester, {
    Size size = deskSize,
  }) async {
    await env.createFirstSupervisor(testSetup);
    await env.addReceptionist('desk');
    await env.ensureDrawerStarted(counted: 500);
    await pumpAt(tester, size);
    await signInAs(tester, 'desk', 'desk-pass');
    await tapKey(tester, 'shift.submit');
  }

  Finder inTab(String route, Finder matching) => find.descendant(
    of: find.byKey(ValueKey('nav.$route')),
    matching: matching,
  );

  Color? textColour(WidgetTester tester, String route, String label) =>
      tester.widget<Text>(inTab(route, find.text(label))).style?.color;

  Color? iconColour(WidgetTester tester, String route) =>
      tester.widget<Icon>(inTab(route, find.byType(Icon)).first).color;

  /// The fill of the tab's own Material (its hover state).
  Color? tabFill(WidgetTester tester, String route) =>
      tester.widget<Material>(inTab(route, find.byType(Material)).first).color;

  testWidgets('the bar: marine-tint with a 1 px field-border line, same '
      'shape', (tester) async {
    await receptionistIn(tester);
    final bar = tester.widget<Container>(
      find.byKey(const ValueKey('shell.topBar')),
    );
    final box = bar.decoration! as BoxDecoration;
    expect(box.color, c.marineTint);
    expect((box.border! as Border).top.color, c.fieldBorder);
    expect((box.border! as Border).top.width, 1);
    expect(box.borderRadius, BorderRadius.circular(Radii.floatingBar));
  });

  testWidgets('the active tab is a solid marine 44 px pill behind it, '
      'white icon and label; no underline; inactive tabs ink-soft', (
    tester,
  ) async {
    await receptionistIn(tester);
    final pill = find.byKey(const ValueKey('shell.indicator'));
    final pillRect = tester.getRect(
      find.descendant(of: pill, matching: find.byType(DecoratedBox)),
    );
    final tabRect = tester.getRect(
      find.byKey(const ValueKey('nav.${Routes.home}')),
    );
    expect(pillRect.height, Sizes.target);
    expect(pillRect, tabRect, reason: 'the pill is the active tab');
    final deco = tester.widget<DecoratedBox>(
      find.descendant(of: pill, matching: find.byType(DecoratedBox)),
    );
    expect((deco.decoration as BoxDecoration).color, c.marine);
    expect(
      (deco.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(Radii.tab),
    );

    expect(textColour(tester, Routes.home, 'Beds'), c.white);
    expect(iconColour(tester, Routes.home), c.white);
    expect(textColour(tester, Routes.receipts, 'Receipts'), c.inkSoft);
    expect(iconColour(tester, Routes.receipts), c.inkSoft);
    // The tab is see-through, so the pill shows; nothing 3 px tall is left.
    expect(tabFill(tester, Routes.home), Colors.transparent);
    expect(tabFill(tester, Routes.receipts), Colors.transparent);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SizedBox && w.height == 3 || w is Positioned && w.height == 3,
      ),
      findsNothing,
    );
  });

  testWidgets('the pill slides to the tab chosen over 200 ms ease-out', (
    tester,
  ) async {
    await receptionistIn(tester);
    final pill = find.byKey(const ValueKey('shell.indicator'));
    final slide = tester.widget<AnimatedPositioned>(pill);
    expect(slide.duration, const Duration(milliseconds: 200));
    expect(slide.curve, Curves.easeOut);
    await tapNav(tester, Routes.receipts);
    expect(
      tester.getRect(
        find.descendant(of: pill, matching: find.byType(DecoratedBox)),
      ),
      tester.getRect(find.byKey(const ValueKey('nav.${Routes.receipts}'))),
    );
    expect(textColour(tester, Routes.receipts, 'Receipts'), c.white);
    expect(textColour(tester, Routes.home, 'Beds'), c.inkSoft);
  });

  testWidgets('reduced motion: the pill moves at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await receptionistIn(tester);
    final slide = tester.widget<AnimatedPositioned>(
      find.byKey(const ValueKey('shell.indicator')),
    );
    expect(slide.duration, Duration.zero);
  });

  testWidgets('hover on an inactive tab: a white pill; never on the active '
      'one', (tester) async {
    await receptionistIn(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('nav.${Routes.receipts}'))),
    );
    await tester.pumpAndSettle();
    expect(tabFill(tester, Routes.receipts), c.white);
    expect(textColour(tester, Routes.receipts, 'Receipts'), c.ink);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('nav.${Routes.home}'))),
    );
    await tester.pumpAndSettle();
    expect(tabFill(tester, Routes.home), Colors.transparent);
    expect(textColour(tester, Routes.home, 'Beds'), c.white);
  });

  testWidgets('status, the user and Lock sit on white chips; badges stay '
      'butter', (tester) async {
    await receptionistIn(tester);
    Color? fill(String key) => tester
        .widget<Material>(
          find
              .ancestor(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;
    final sync = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey('shell.syncPill')),
            matching: find.byType(Material),
          )
          .first,
    );
    // The test desk isn't connected: a warning keeps its butter. "Online"
    // and "Syncing" (no fill of their own) are white chips.
    expect(sync.color, c.butter);
    expect(fill('shell.user'), c.white);
    final lock = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey('shell.lock')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(lock.color, c.white);
  });

  testWidgets('keyboard focus on the marine pill: a white inner ring and the '
      'marine ring outside it; an inactive tab keeps the marine ring alone', (
    tester,
  ) async {
    await receptionistIn(tester);
    FocusRingPainter painterOf(String route) =>
        tester
                .widget<CustomPaint>(
                  find
                      .descendant(
                        of: find.byKey(ValueKey('nav.$route')),
                        matching: find.byWidgetPredicate(
                          (w) =>
                              w is CustomPaint &&
                              w.foregroundPainter is FocusRingPainter,
                        ),
                      )
                      .first,
                )
                .foregroundPainter!
            as FocusRingPainter;
    expect(painterOf(Routes.home).inner, c.white);
    expect(painterOf(Routes.home).color, c.marine);
    expect(painterOf(Routes.receipts).inner, isNull);
    // Reach the active tab with the keyboard: its ring shows.
    for (var i = 0; i < 8 && !painterOf(Routes.home).show; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(painterOf(Routes.home).show, isTrue);
  });

  testWidgets('the narrow drawer: the head in marine-tint, the active row '
      'solid marine with white text', (tester) async {
    await env.createFirstSupervisor(testSetup);
    await pumpAt(tester, const Size(768, 1024));
    await signInAs(tester, 'supervisor', 'super-pass');
    await tapKey(tester, 'shell.menu');
    final head = tester.widget<Container>(
      find.byKey(const ValueKey('shell.drawer.head')),
    );
    final box = head.decoration! as BoxDecoration;
    expect(box.color, c.marineTint);
    expect((box.border! as Border).bottom.color, c.fieldBorder);

    final active = find.byKey(const ValueKey('nav.${Routes.home}'));
    final row = tester.widget<Material>(
      find.ancestor(of: active, matching: find.byType(Material)).first,
    );
    expect(row.color, c.marine);
    expect(
      tester
          .widget<Text>(
            find.descendant(of: active, matching: find.byType(Text)),
          )
          .style
          ?.color,
      c.white,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: active, matching: find.byType(Icon)),
          )
          .color,
      c.white,
    );
    // Each row's label sits in the middle of its 48 px row.
    for (final route in [Routes.home, Routes.receipts]) {
      final row = find.byKey(ValueKey('nav.$route'));
      final label = find.descendant(of: row, matching: find.byType(Text));
      expect(
        (tester.getCenter(label).dy - tester.getCenter(row).dy).abs(),
        lessThan(1),
        reason: route,
      );
    }
    final other = find.byKey(const ValueKey('nav.${Routes.receipts}'));
    expect(
      tester
          .widget<Material>(
            find.ancestor(of: other, matching: find.byType(Material)).first,
          )
          .color,
      isNot(c.marine),
    );
  });

  testWidgets('Setup ▾ and the user menu stay white cards', (tester) async {
    await env.createFirstSupervisor(testSetup);
    await pumpAt(tester, deskSize);
    await signInAs(tester, 'supervisor', 'super-pass');
    await tapKey(tester, 'nav.group.setup');
    final card = tester.widget<Container>(
      find.byKey(const ValueKey('shell.menuCard')),
    );
    expect((card.decoration! as BoxDecoration).color, c.white);
  });
}
