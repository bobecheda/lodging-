import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/app/widgets/title_count.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';

import '../../features/owner_app/presentation/owner_app_test.dart'
    show pumpOwnerApp;
import '../../helpers/fake_owner_cloud.dart';

/// Counts that ask for attention are butter, not red (8 Dec 2026): Cash's
/// "To review" and Today's "Needs you", on the phone and the desk.
void main() {
  const c = LodgingColors.light;

  /// The badge's fill and its number's colour.
  (Color?, Color?) coloursOf(WidgetTester tester, Finder badge) {
    final box = tester.widget<Container>(
      find.descendant(of: badge, matching: find.byType(Container)).first,
    );
    final number = tester.widget<Text>(
      find.descendant(of: badge, matching: find.byType(Text)),
    );
    return ((box.decoration! as BoxDecoration).color, number.style?.color);
  }

  testWidgets('a count badge: butter with butterText', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLodgingTheme(),
        home: const Scaffold(body: Center(child: TitleCount(3))),
      ),
    );
    expect(find.text('3'), findsOneWidget);
    expect(coloursOf(tester, find.byType(TitleCount)), (
      c.butter,
      c.butterText,
    ));
  });

  testWidgets('the phone’s Today: the Needs you count is butter', (
    tester,
  ) async {
    final now = nairobiInstant(2026, 10, 24, 9, 30);
    final clock = FixedClock(now);
    final cloud = FakeOwnerCloud(serverNow: () => clock.now())
      ..stored = FakeOwnerCloud.owner;
    seedOwnerLodging(cloud, now);
    await pumpOwnerApp(tester, cloud, clock);
    final badge = find.byKey(const ValueKey('today.attention.count'));
    expect(badge, findsOneWidget);
    expect(tester.widget(badge), isA<TitleCount>());
    expect(coloursOf(tester, badge), (c.butter, c.butterText));
  });
}
