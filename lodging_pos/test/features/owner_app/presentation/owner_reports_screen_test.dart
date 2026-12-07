import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';

import '../../../helpers/fake_owner_cloud.dart';
import '../../../helpers/fixtures.dart' show tapKey;
import 'owner_app_test.dart' show pumpOwnerApp, phone, smallPhone;
import 'owner_frame_test.dart' show expectNoTinyText;

/// More → Reports on the phone (PR 10a): the month picker and the Monthly
/// summary. The figures' rules are tested in
/// `test/features/reports/domain/`, and against the desk in
/// `parity_test.dart`; here, the screen.
void main() {
  final now = nairobiInstant(2026, 10, 24, 9, 30); // Saturday
  late FixedClock clock;
  late FakeOwnerCloud cloud;

  setUp(() {
    clock = FixedClock(now);
    cloud = FakeOwnerCloud(serverNow: () => clock.now())
      ..stored = FakeOwnerCloud.owner;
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

  Future<void> reveal(WidgetTester tester, String key, {bool up = false}) =>
      tester.scrollUntilVisible(
        find.byKey(ValueKey(key)),
        up ? -200 : 200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('owner.reports')),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  Future<void> openReports(WidgetTester tester, {Size size = phone}) async {
    await pumpOwnerApp(tester, cloud, clock, size: size);
    await tapKey(tester, 'owner.nav.more');
    await tapKey(tester, 'owner.more.reports');
  }

  /// A September payment, so September can be picked.
  void addSeptember() => cloud.table('payments').add({
    'id': 'p-sep',
    'shift_id': 's-2',
    'taken_by': 'u-desk',
    'received_at': nairobiInstant(2026, 9, 20, 19).toIso8601String(),
    'amount': 1500,
    'method': 'paybill',
  });

  testWidgets('More: Reports is the first line', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    await tapKey(tester, 'owner.nav.more');
    final rows = [
      for (final key in ['reports', 'cash', 'audit', 'staff', 'password'])
        tester.getTopLeft(find.byKey(ValueKey('owner.more.$key'))).dy,
    ];
    expect(rows, [...rows]..sort());
    expect(text(tester, 'owner.more.reports'), 'Reports');
  });

  testWidgets('this month to date; the figures Money shows for the month, '
      'shown the same', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    await tapKey(tester, 'owner.nav.money');
    final money = {
      for (final key in ['net', 'received', 'refunds', 'cash', 'mpesa'])
        key: text(tester, 'owner.money.$key'),
    };
    await tapKey(tester, 'owner.nav.more');
    await tapKey(tester, 'owner.more.reports');
    expect(text(tester, 'reports.month.label'), 'October 2026 (to date)');
    expect(text(tester, 'report.net'), money['net']);
    expect(text(tester, 'report.received'), money['received']);
    expect(text(tester, 'report.refundsPaid'), money['refunds']);
    // 1,400 by M-Pesa; the 700 cash voided; 2,800 cash yesterday.
    expect(text(tester, 'report.net'), 'KES 4,200');
    expect(text(tester, 'report.voided'), 'KES 700 voided, not counted.');
    await reveal(tester, 'report.mpesa');
    expect(text(tester, 'report.cash'), money['cash']);
    expect(text(tester, 'report.mpesa'), money['mpesa']);
    await reveal(tester, 'report.overstays');
    expect(text(tester, 'report.checkIns'), '2');
    expect(text(tester, 'report.voids'), '1 · KES 700');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the month picker: back to the first month with a payment; '
      'a past month has no "(to date)"', (tester) async {
    addSeptember();
    await openReports(tester);
    await tapKey(tester, 'reports.month');
    expect(find.byKey(const ValueKey('reports.month.2026-10')), findsOne);
    expect(find.byKey(const ValueKey('reports.month.2026-09')), findsOne);
    expect(find.byKey(const ValueKey('reports.month.2026-08')), findsNothing);
    await tapKey(tester, 'reports.month.2026-09');
    expect(text(tester, 'reports.month.label'), 'September 2026');
    expect(text(tester, 'report.net'), 'KES 1,500');
    expect(text(tester, 'report.net.vs'), 'Nothing taken in August to compare');
    await tapKey(tester, 'reports.month');
    await tapKey(tester, 'reports.month.2026-10');
    expect(text(tester, 'reports.month.label'), 'October 2026 (to date)');
    expect(text(tester, 'report.net.vs'), contains('vs September'));
  });

  testWidgets('the months open over the bottom bar: every month can be '
      'tapped', (tester) async {
    for (final (id, month) in [('p-jul', 7), ('p-aug', 8), ('p-sep', 9)]) {
      cloud.table('payments').add({
        'id': id,
        'shift_id': 's-2',
        'taken_by': 'u-desk',
        'received_at': nairobiInstant(2026, month, 20, 19).toIso8601String(),
        'amount': 1500,
        'method': 'cash',
      });
    }
    await openReports(tester, size: smallPhone);
    await tapKey(tester, 'reports.month');
    for (final code in ['2026-10', '2026-09', '2026-08', '2026-07']) {
      expect(
        find.byKey(ValueKey('reports.month.$code')).hitTestable(),
        findsOne,
        reason: code,
      );
    }
    await tester.tap(find.byKey(const ValueKey('reports.month.2026-07')));
    await tester.pumpAndSettle();
    expect(text(tester, 'reports.month.label'), 'July 2026');
  });

  testWidgets('offline after a load: the figures stay, "No internet. '
      'Showing what was loaded at …"', (tester) async {
    await openReports(tester);
    cloud.offline = true;
    await tester.fling(
      find.byKey(const ValueKey('owner.reports')),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(
      text(tester, 'owner.reports.offline'),
      'No internet. Showing what was loaded at 09:30.',
    );
    expect(text(tester, 'report.net'), 'KES 4,200');
  });

  testWidgets('a failure: "Reports couldn’t be loaded." and Try again, never '
      'the error', (tester) async {
    await pumpOwnerApp(tester, cloud, clock);
    await tapKey(tester, 'owner.nav.more');
    cloud.refuseWith = 'PGRST301 JWT expired';
    await tapKey(tester, 'owner.more.reports');
    expect(
      text(tester, 'owner.reports.problem'),
      'Reports couldn’t be loaded.',
    );
    expect(find.textContaining('PGRST301'), findsNothing);
    cloud.refuseWith = null;
    await tapKey(tester, 'owner.reports.retry');
    expect(find.byKey(const ValueKey('report.summary')), findsOneWidget);
  });

  group('fits a phone, text ×1 and ×1.5, nothing under 12 px', () {
    for (final size in [smallPhone, phone]) {
      for (final scale in [1.0, 1.5]) {
        final label = '${size.width.toInt()}×${size.height.toInt()} ×$scale';
        testWidgets('$label: Reports, the month picker', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addSeptember();
          await openReports(tester, size: size);
          for (final key in [
            'report.netCard',
            'report.split',
            'report.occupancyCard',
            'report.categories',
            'report.counts',
          ]) {
            await reveal(tester, key);
            expectNoTinyText(tester, '$label $key');
          }
          await reveal(tester, 'reports.month', up: true);
          await tapKey(tester, 'reports.month');
          expectNoTinyText(tester, '$label months');
          await tapKey(tester, 'reports.month.2026-09');
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
