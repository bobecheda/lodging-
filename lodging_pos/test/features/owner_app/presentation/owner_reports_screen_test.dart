import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/app/theme/receipt_print_style.dart';
import 'package:lodging_pos/app/theme/theme.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/owner_app/presentation/owner_report_pdf.dart';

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

  group('Cash & staff (10b)', () {
    testWidgets('one line a person, most problems first; a person opens '
        'their counts and shifts', (tester) async {
      await openReports(tester);
      await reveal(tester, 'report.person.u-sup');
      double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
      expect(top('report.person.u-desk'), lessThan(top('report.person.u-sup')));
      expect(
        text(tester, 'report.person.u-desk.summary'),
        '2 shifts · 1 needed review · short KES 300 · over KES 200',
      );
      expect(text(tester, 'report.person.u-sup.summary'), '1 shift');
      expect(
        find.byKey(const ValueKey('report.person.u-desk.open')),
        findsNothing,
      );

      await tapKey(tester, 'report.person.u-desk');
      await reveal(tester, 'report.person.u-desk.open');
      expect(text(tester, 'report.person.u-desk.firstTime'), '1');
      expect(text(tester, 'report.person.u-desk.recount'), '0');
      expect(
        (
          text(tester, 'report.person.u-desk.reviews'),
          text(tester, 'report.person.u-desk.reviews.detail'),
        ),
        ('1', '0 approved · 0 rejected · 1 waiting'),
      );
      expect(text(tester, 'report.person.u-desk.short'), 'KES 300');
      expect(text(tester, 'report.person.u-desk.over'), 'KES 200');
      expect(text(tester, 'report.person.u-desk.voids'), '0');
      expect(text(tester, 'report.person.u-desk.refunds'), '1 · KES 1,400');
      await reveal(tester, 'report.person.u-desk.shift.s-1');
      expect(
        text(tester, 'report.person.u-desk.shift.s-1.result'),
        'Short KES 300 · waiting for review',
      );
      expect(
        text(tester, 'report.person.u-desk.shift.s-2.figures'),
        'Expected KES 3,000 · counted KES 3,200',
      );
      expect(
        text(tester, 'report.person.u-desk.shift.s-2.result'),
        'Over KES 200',
      );

      await tapKey(tester, 'report.person.u-sup');
      await reveal(tester, 'report.person.u-sup.voids');
      expect(text(tester, 'report.person.u-sup.voids'), '1');
      await reveal(tester, 'report.person.u-sup.shift.s-3');
      expect(
        text(tester, 'report.person.u-sup.shift.s-3.result'),
        'Still open',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('someone with no shift who made a void is listed: what '
        'they did on their line, in red; opened, only their voids, refund '
        'requests and "No shifts"', (tester) async {
      cloud.table('voids').add({
        'id': 'v-owner',
        'target_type': 'payment',
        'target_id': 'p-elsewhere', // only who and when matter here
        'reason': 'Wrong amount',
        'voided_by': 'u-owner',
        'voided_at': nairobiInstant(2026, 10, 23, 12).toIso8601String(),
      });
      await openReports(tester);
      await reveal(tester, 'report.person.u-owner');
      double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
      // No problems: after the people who have some.
      expect(
        top('report.person.u-desk'),
        lessThan(top('report.person.u-owner')),
      );
      expect(
        text(tester, 'report.person.u-owner.summary'),
        'No shifts · 1 void',
      );
      final summary = tester.widget<Text>(
        find.byKey(const ValueKey('report.person.u-owner.summary')),
      );
      expect(summary.style?.color, LodgingColors.light.redText);
      expect(find.text('Amina Owner'), findsOneWidget);
      await tapKey(tester, 'report.person.u-owner');
      await reveal(tester, 'report.person.u-owner.noShifts');
      for (final figure in [
        'firstTime',
        'recount',
        'reviews',
        'short',
        'over',
      ]) {
        expect(
          find.byKey(ValueKey('report.person.u-owner.$figure')),
          findsNothing,
          reason: figure,
        );
      }
      expect(text(tester, 'report.person.u-owner.voids'), '1');
      expect(text(tester, 'report.person.u-owner.refunds'), '0');
      expect(text(tester, 'report.person.u-owner.noShifts'), 'No shifts');
    });

    testWidgets('the drawer: checks, collections, the starting cash', (
      tester,
    ) async {
      await openReports(tester);
      await reveal(tester, 'report.drawer.start');
      expect(text(tester, 'report.drawer.checks'), '0');
      expect(text(tester, 'report.drawer.collections'), 'None');
      expect(text(tester, 'report.drawer.start'), 'KES 500');
      expect(text(tester, 'report.drawer.start.detail'), 'Counted Thu 22 Oct');
    });
  });

  group('Occupancy & beds (10b)', () {
    testWidgets('a bar a day to today, today marked, said in words too', (
      tester,
    ) async {
      await openReports(tester);
      await reveal(tester, 'report.weekdays');
      final bars = find.byWidgetPredicate(
        (w) => switch (w.key) {
          ValueKey<String>(:final value) => value.startsWith('report.day.'),
          _ => false,
        },
      );
      expect(bars, findsNWidgets(24));
      expect(
        find.byKey(const ValueKey('report.day.2026-10-24.today')),
        findsOne,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('Occupancy by day.*highest 100% on Fri 23 Oct'),
        ),
        findsOne,
      );
      expect(
        text(tester, 'report.weekdays'),
        'Busiest: Friday · quietest: Monday',
      );
    });

    testWidgets('categories, stays, overstays and beds', (tester) async {
      await openReports(tester);
      await reveal(tester, 'report.occ.category.Deluxe');
      expect(text(tester, 'report.occ.category.Deluxe'), 'Deluxe 4 nights 8%');
      await reveal(tester, 'report.stays.average');
      expect(text(tester, 'report.stays.count'), '2');
      expect(text(tester, 'report.stays.average'), '2 nights');
      await reveal(tester, 'report.overstays.longest');
      expect(text(tester, 'report.overstays.count'), '0');
      expect(text(tester, 'report.overstays.total'), '—');
      expect(text(tester, 'report.overstays.longest'), '—');
      await reveal(tester, 'report.bed.b-5b');
      expect(text(tester, 'report.bed.b-5a'), 'Room 5 · Bed A 2 nights');
      expect(text(tester, 'report.bed.b-5b'), 'Room 5 · Bed B 2 nights');
      double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
      expect(top('report.beds.most'), lessThan(top('report.beds.least')));
    });
  });

  group('Download PDF (10c)', () {
    late _SharedPdfs shared;
    late ReceiptFonts fonts;

    Future<void> openWithPdf(WidgetTester tester) async {
      shared = _SharedPdfs();
      fonts = (await tester.runAsync(() => ReceiptFonts.load(rootBundle)))!;
      await pumpOwnerApp(
        tester,
        cloud,
        clock,
        overrides: [
          reportPdfOutputProvider.overrideWithValue(shared),
          reportFontsProvider.overrideWith((ref) async => fonts),
        ],
      );
      await tapKey(tester, 'owner.nav.more');
      await tapKey(tester, 'owner.more.reports');
    }

    /// Taps Download PDF and lets the PDF be made (real work, so outside
    /// the test's fake time).
    Future<void> download(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('reports.pdf')));
      await tester.pump();
      for (var i = 0; i < 50 && shared.done == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('under the month: the month shown as an A4 PDF through the '
        'share sheet, named for the lodging and the month', (tester) async {
      await openWithPdf(tester);
      final button = find.byKey(const ValueKey('reports.pdf'));
      expect(
        find.descendant(of: button, matching: find.text('Download PDF')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(button).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const ValueKey('reports.month'))).dy,
        ),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      await download(tester);
      expect(shared.files, hasLength(1));
      expect(shared.files.single.name, 'UB40 report October 2026.pdf');
      expect(ascii.decode(shared.files.single.pdf.sublist(0, 5)), '%PDF-');
      expect(find.byKey(const ValueKey('reports.pdf.error')), findsNothing);
    });

    testWidgets('the month picked is the one in the file', (tester) async {
      addSeptember();
      await openWithPdf(tester);
      await tapKey(tester, 'reports.month');
      await tapKey(tester, 'reports.month.2026-09');
      await download(tester);
      expect(shared.files.single.name, 'UB40 report September 2026.pdf');
    });

    testWidgets('when the share fails: "The PDF couldn’t be made. Try '
        'again." under the button, which works again', (tester) async {
      await openWithPdf(tester);
      shared.fail = true;
      await download(tester);
      expect(
        text(tester, 'reports.pdf.error'),
        'The PDF couldn’t be made. Try again.',
      );
      shared.fail = false;
      await download(tester);
      expect(shared.files, hasLength(1));
      expect(find.byKey(const ValueKey('reports.pdf.error')), findsNothing);
    });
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
            'report.drawer',
            'report.staff',
            'report.days',
            'report.occ.categories',
            'report.stays',
            'report.overstaysCard',
            'report.beds',
          ]) {
            await reveal(tester, key);
            expectNoTinyText(tester, '$label $key');
          }
          // A person opened: their long figures wrap, never overflow.
          await reveal(tester, 'report.person.u-desk', up: true);
          await tapKey(tester, 'report.person.u-desk');
          for (final key in [
            'report.person.u-desk.reviews',
            'report.person.u-desk.refunds',
            'report.person.u-desk.shift.s-2.figures',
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

/// The share sheet, in memory.
final class _SharedPdfs implements ReportPdfOutput {
  final files = <({String name, Uint8List pdf})>[];
  var fail = false;

  /// Shares tried, failed or not.
  var done = 0;

  @override
  Future<void> share(Uint8List pdf, {required String fileName}) async {
    done++;
    if (fail) throw StateError('share failed');
    files.add((name: fileName, pdf: pdf));
  }
}
