import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/dashboard/presentation/today_cards.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';

/// Today's shared cards (v2 PR 9a): the phone's and the desk owner's.
void main() {
  final colours = LodgingColors.light;
  final now = nairobiInstant(2026, 11, 26, 9); // Thu 26 Nov

  Future<void> pump(WidgetTester tester, Widget card) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLodgingTheme(),
        home: Scaffold(
          body: ListView(padding: const EdgeInsets.all(16), children: [card]),
        ),
      ),
    );
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  TodaysMoney money({int cash = 2000, int mpesa = 3000, int lastWeek = 0}) =>
      TodaysMoney(
        today: Takings(cash: cash, mpesa: mpesa),
        lastWeek: lastWeek,
      );

  ThisMonth month({required int occupancy, required int before}) => ThisMonth(
    revenue: 40000,
    revenueLastMonth: 50000,
    lastMonthPoint: nairobiInstant(2026, 10, 26, 9),
    occupancy: occupancy,
    occupancyLastMonth: before,
  );

  group('trend arrows: a text-sized ▲ or ▼ before the number, never a '
      'small grey caret', () {
    void expectArrow(
      WidgetTester tester,
      String key, {
      required bool up,
      required Color colour,
    }) {
      final arrow = find.byKey(ValueKey('$key.${up ? 'up' : 'down'}'));
      expect(arrow, findsOneWidget, reason: key);
      expect(tester.widget<TrendArrow>(arrow).colour, colour, reason: key);
      final label = find.byKey(ValueKey(key));
      final fontSize = tester.widget<Text>(label).style!.fontSize!;
      final size = tester.getSize(arrow);
      expect(size.height, greaterThanOrEqualTo(fontSize * 0.6), reason: key);
      expect(size.height, lessThanOrEqualTo(fontSize * 1.2), reason: key);
      // Before the number, on the same line.
      expect(
        tester.getRect(arrow).right,
        lessThanOrEqualTo(tester.getRect(label).left),
      );
      expect(
        (tester.getCenter(arrow).dy - tester.getCenter(label).dy).abs(),
        lessThan(3),
      );
    }

    testWidgets('on white: ▲ green, ▼ red text; the words carry the '
        'direction too', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, MonthCard(month(occupancy: 10, before: 3), now: now));
      expectArrow(
        tester,
        'today.month.occupancyVs',
        up: true,
        colour: colours.green,
      );
      expect(text(tester, 'today.month.occupancyVs'), '7 pts vs Oct');
      expectArrow(
        tester,
        'today.month.revenueVs',
        up: false,
        colour: colours.redText,
      );
      expect(find.bySemanticsLabel(RegExp('Up 7 pts vs Oct')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Down 20% vs 26 Oct')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.arrow_drop_up_rounded), findsNothing);
      expect(find.byIcon(Icons.arrow_drop_down_rounded), findsNothing);

      await pump(tester, MonthCard(month(occupancy: 3, before: 6), now: now));
      expectArrow(
        tester,
        'today.month.occupancyVs',
        up: false,
        colour: colours.redText,
      );
      expect(text(tester, 'today.month.occupancyVs'), '3 pts vs Oct');
      semantics.dispose();
    });

    testWidgets('on the marine hero: the light tints, for contrast', (
      tester,
    ) async {
      await pump(
        tester,
        MoneyCard(money(), vsLine: '▲ 8% vs last Thursday (KES 4,600)'),
      );
      expectArrow(
        tester,
        'today.money.vs',
        up: true,
        colour: colours.greenTint,
      );
      await pump(
        tester,
        MoneyCard(money(), vsLine: '▼ 12% vs last Thursday (KES 5,700)'),
      );
      expectArrow(tester, 'today.money.vs', up: false, colour: colours.redTint);
      expect(
        text(tester, 'today.money.vs'),
        '12% vs last Thursday (KES 5,700)',
      );
    });

    testWidgets('no change, no arrow', (tester) async {
      await pump(
        tester,
        MoneyCard(money(), vsLine: 'Nothing taken by now last Thursday'),
      );
      expect(find.byType(TrendArrow), findsNothing);
      expect(
        text(tester, 'today.money.vs'),
        'Nothing taken by now last Thursday',
      );
    });
  });

  group('Collected today: the marine hero', () {
    testWidgets('marine card, white money, light label', (tester) async {
      await pump(tester, MoneyCard(money(), vsLine: '▲ 8% vs last Thursday'));
      final hero = tester.widget<Container>(
        find.byKey(const ValueKey('today.money')),
      );
      expect((hero.decoration! as BoxDecoration).color, colours.marine);
      expect(find.text('Collected today'), findsOneWidget);
      final total = tester.widget<Text>(
        find.byKey(const ValueKey('today.money.total')),
      );
      expect(total.data, 'KES 5,000');
      expect(total.style!.color, colours.white);
      expect(text(tester, 'today.money.cash'), 'KES 2,000');
      expect(text(tester, 'today.money.mpesa'), 'KES 3,000');
    });
  });

  group('Beds now: v2 colours; a count of 0 is calm', () {
    BoxDecoration box(WidgetTester tester, String key) =>
        tester
                .widget<Container>(find.byKey(ValueKey('today.beds.$key')))
                .decoration!
            as BoxDecoration;
    Color border(BoxDecoration d) => (d.border! as Border).top.color;

    testWidgets('counts above 0 wear their status', (tester) async {
      await pump(
        tester,
        const BedsCard(BedsNow(occupied: 3, overstay: 2, toClean: 1, ready: 4)),
      );
      expect(find.text('Beds now'), findsOneWidget);
      expect(box(tester, 'occupied').color, colours.marineTint);
      expect(box(tester, 'overstay').color, colours.red);
      expect(box(tester, 'toClean').color, colours.butter);
      expect(box(tester, 'ready').color, colours.white);
      expect(border(box(tester, 'ready')), colours.marine);
    });

    testWidgets('0 Overstay and 0 To clean: no red, no butter', (tester) async {
      await pump(
        tester,
        const BedsCard(BedsNow(occupied: 0, overstay: 0, toClean: 0, ready: 0)),
      );
      for (final key in ['occupied', 'overstay', 'toClean', 'ready']) {
        expect(box(tester, key).color, colours.white, reason: key);
        expect(border(box(tester, key)), colours.line, reason: key);
      }
    });
  });

  group('Needs you and Drawer should hold', () {
    testWidgets('"Needs you", and its empty line', (tester) async {
      await pump(tester, const AttentionCard(rows: []));
      expect(find.text('Needs you'), findsOneWidget);
      expect(find.text('Nothing needs you right now.'), findsOneWidget);
    });

    testWidgets('the amount and "Last count Tue 14:10 · Mary"', (tester) async {
      final tue = nairobiInstant(2026, 11, 24, 14, 10);
      await pump(
        tester,
        DrawerCard(
          DrawerHold(
            amount: 6800,
            lastCount: DrawerAnchor(
              id: 's1',
              kind: AnchorKind.close,
              at: tue,
              counted: 6800,
              countedBy: 'Mary Wanjiku',
            ),
          ),
          now: now,
        ),
      );
      expect(find.text('Drawer should hold'), findsOneWidget);
      expect(text(tester, 'today.drawer.amount'), 'KES 6,800');
      expect(
        text(tester, 'today.drawer.lastCount'),
        'Last count Tue 14:10 · Mary',
      );
    });

    testWidgets('before the starting cash: "Not counted yet"', (tester) async {
      await pump(tester, DrawerCard(null, now: now));
      expect(text(tester, 'today.drawer.amount'), 'Not counted yet');
      expect(
        find.byKey(const ValueKey('today.drawer.lastCount')),
        findsNothing,
      );
    });
  });
}
