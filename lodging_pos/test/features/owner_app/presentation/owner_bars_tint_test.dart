import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/app/widgets/focus_ring.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';

import '../../../helpers/fake_owner_cloud.dart';
import '../../../helpers/fixtures.dart' show tapKey;
import 'owner_app_test.dart' show pumpOwnerApp, phone, smallPhone;
import 'owner_frame_test.dart' show expectNoTinyText;

/// The phone's bars in light blue (brief, "Bars in light blue", 7 Dec
/// 2026): marine-tint top and bottom bars with a field-border line, the
/// freshness and the desk on white pills, the active tab a solid marine
/// pill (52×28) with a white icon that moves with the tab-change motion.
void main() {
  const c = LodgingColors.light;
  final now = nairobiInstant(2026, 10, 24, 9, 30);
  late FixedClock clock;
  late FakeOwnerCloud cloud;

  setUp(() {
    clock = FixedClock(now);
    cloud = FakeOwnerCloud(serverNow: () => clock.now())
      ..stored = FakeOwnerCloud.owner;
    seedOwnerLodging(cloud, now);
  });

  BoxDecoration decorationOf(WidgetTester tester, String key) =>
      tester.widget<Container>(find.byKey(ValueKey(key))).decoration!
          as BoxDecoration;

  Finder inTab(String tab, Finder matching) => find.descendant(
    of: find.byKey(ValueKey('owner.nav.$tab')),
    matching: matching,
  );

  testWidgets('the top bar: marine-tint, a field-border line at the bottom, '
      'the date in marine; freshness and the desk on white pills', (
    tester,
  ) async {
    await pumpOwnerApp(tester, cloud, clock);
    final header = decorationOf(tester, 'owner.header');
    expect(header.color, c.marineTint);
    expect((header.border! as Border).bottom.color, c.fieldBorder);
    expect((header.border! as Border).bottom.width, 1);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('owner.date')))
          .style
          ?.color,
      c.marine,
    );
    for (final pill in ['owner.updated.pill', 'owner.desk.pill']) {
      final box = decorationOf(tester, pill);
      expect(box.color, c.white, reason: pill);
      expect(box.borderRadius, BorderRadius.circular(Radii.pill));
    }
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('owner.updated')))
          .style
          ?.color,
      c.inkSoft,
    );
  });

  testWidgets('the bottom bar: marine-tint with a field-border line at the '
      'top; the active tab a solid marine 52×28 pill, white icon, label '
      'marine 600; the others ink-soft', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    final bar = decorationOf(tester, 'owner.nav');
    expect(bar.color, c.marineTint);
    expect((bar.border! as Border).top.color, c.fieldBorder);

    final pill = find.byKey(const ValueKey('owner.nav.pill'));
    expect(tester.getSize(pill), const Size(52, 28));
    final fill = tester.widget<DecoratedBox>(
      find.descendant(of: pill, matching: find.byType(DecoratedBox)),
    );
    expect((fill.decoration as BoxDecoration).color, c.marine);
    expect(
      (fill.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(14),
    );
    // Behind Today's icon.
    expect(
      (tester.getCenter(pill) -
              tester.getCenter(inTab('today', find.byType(Icon))))
          .distance,
      lessThan(0.5),
    );
    expect(
      tester.widget<Icon>(inTab('today', find.byType(Icon))).color,
      c.white,
    );
    final active = tester.widget<Text>(inTab('today', find.text('Today')));
    expect(active.style?.color, c.marine);
    expect(active.style?.fontWeight, FontWeight.w600);
    expect(
      tester.widget<Icon>(inTab('money', find.byType(Icon))).color,
      c.inkSoft,
    );
    expect(
      tester.widget<Text>(inTab('money', find.text('Money'))).style?.color,
      c.inkSoft,
    );
  });

  testWidgets('the pill moves to the tab chosen with the tab-change motion; '
      'tabs are buttons, the active one selected', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    final pill = find.byKey(const ValueKey('owner.nav.pill'));
    final move = tester.widget<AnimatedPositioned>(pill);
    expect(move.duration, const Duration(milliseconds: 200));
    expect(move.curve, Curves.easeOut);
    await tapKey(tester, 'owner.nav.money');
    expect(
      (tester.getCenter(pill) -
              tester.getCenter(inTab('money', find.byType(Icon))))
          .distance,
      lessThan(0.5),
    );
    expect(
      tester.widget<Icon>(inTab('money', find.byType(Icon))).color,
      c.white,
    );
    expect(
      tester.widget<Icon>(inTab('today', find.byType(Icon))).color,
      c.inkSoft,
    );
    // More's pages keep More active.
    await tapKey(tester, 'owner.nav.more');
    await tapKey(tester, 'owner.more.reports');
    expect(
      (tester.getCenter(pill) -
              tester.getCenter(inTab('more', find.byType(Icon))))
          .distance,
      lessThan(0.5),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('owner.nav.more'))),
      isSemantics(
        label: 'More',
        isButton: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('reduced motion: the pill moves at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpOwnerApp(tester, cloud, clock);
    expect(
      tester
          .widget<AnimatedPositioned>(
            find.byKey(const ValueKey('owner.nav.pill')),
          )
          .duration,
      Duration.zero,
    );
  });

  testWidgets('keyboard focus on the active tab: the white inner ring and '
      'the marine outer ring', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    FocusRingPainter painterOf(String tab) =>
        tester
                .widget<CustomPaint>(
                  inTab(
                    tab,
                    find.byWidgetPredicate(
                      (w) =>
                          w is CustomPaint &&
                          w.foregroundPainter is FocusRingPainter,
                    ),
                  ).first,
                )
                .foregroundPainter!
            as FocusRingPainter;
    expect(painterOf('today').inner, c.white);
    expect(painterOf('money').inner, isNull);
    for (var i = 0; i < 30 && !painterOf('today').show; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(painterOf('today').show, isTrue);
    // Round the pill, not the whole tab.
    final tab = tester.getRect(find.byKey(const ValueKey('owner.nav.today')));
    final ring = painterOf('today').area!(tab.size).shift(tab.topLeft);
    final pill = tester.getRect(find.byKey(const ValueKey('owner.nav.pill')));
    expect((ring.center - pill.center).distance, lessThan(0.5));
    expect(ring.size, pill.size);
  });

  for (final size in [smallPhone, phone]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('${size.width.toInt()}×${size.height.toInt()} ×$scale: the '
          'bars fit, 44 px tabs, nothing under 12 px', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpOwnerApp(tester, cloud, clock, size: size);
        for (final tab in ['today', 'money', 'beds', 'prices', 'more']) {
          final r = tester.getSize(find.byKey(ValueKey('owner.nav.$tab')));
          expect(r.height, greaterThanOrEqualTo(44), reason: tab);
          expect(r.width, greaterThanOrEqualTo(44), reason: tab);
        }
        expectNoTinyText(tester, 'bars');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
