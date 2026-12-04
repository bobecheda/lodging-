import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/widgets/buttons.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';

import '../../../helpers/fake_owner_cloud.dart';
import '../../../helpers/fixtures.dart' show enterKey, tapKey, testOwner;
import 'owner_app_test.dart' show pumpOwnerApp, phone, smallPhone;
import 'owner_frame_test.dart' show expectNoTinyText;

/// More on the phone: the menu, Cash (v2 PR 9c, which took over Shifts),
/// the Audit trail, Staff and Change password.
void main() {
  final now = nairobiInstant(2026, 10, 24, 9, 30); // Saturday
  late FixedClock clock;
  late FakeOwnerCloud cloud;

  setUp(() {
    clock = FixedClock(now);
    cloud = FakeOwnerCloud(serverNow: () => clock.now())
      ..stored = FakeOwnerCloud.owner;
    seedOwnerLodging(cloud, now);
    seedAuditTrail(cloud, now);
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

  Future<void> reveal(
    WidgetTester tester,
    String key,
    String list, {
    bool up = false,
  }) => tester.scrollUntilVisible(
    find.byKey(ValueKey(key)),
    up ? -200 : 200,
    scrollable: find
        .descendant(
          of: find.byKey(ValueKey(list)),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  Future<void> open(
    WidgetTester tester,
    String item, {
    Size size = phone,
  }) async {
    await pumpOwnerApp(tester, cloud, clock, size: size);
    await tapKey(tester, 'owner.nav.more');
    if (item.isNotEmpty) await tapKey(tester, 'owner.more.$item');
  }

  testWidgets('More: Cash, Audit trail, Staff, Change password, one line '
      'each (no Reports until AD-9); who is signed in; Sign out', (
    tester,
  ) async {
    await open(tester, '');
    for (final (key, title) in [
      ('cash', 'Cash'),
      ('audit', 'Audit trail'),
      ('staff', 'Staff'),
      ('password', 'Change password'),
    ]) {
      expect(text(tester, 'owner.more.$key'), title);
    }
    expect(find.text('Shifts'), findsNothing);
    expect(find.text('Reports'), findsNothing);
    expect(find.byKey(const ValueKey('owner.more.reports')), findsNothing);
    expect(find.textContaining('Who worked'), findsNothing);
    expect(find.text('Owner · UB40'), findsOneWidget);
    expect(text(tester, 'owner.more.email'), testOwnerEmail);
    expect(text(tester, 'owner.more.desk'), 'Desk last synced 3 min ago');
    expect(find.byKey(const ValueKey('owner.signOut')), findsOneWidget);
  });

  group('Cash (v2 PR 9c)', () {
    Future<void> openCash(WidgetTester tester, {Size size = phone}) =>
        open(tester, 'cash', size: size);

    Future<void> showInCash(WidgetTester tester, String key) =>
        reveal(tester, key, 'owner.cash');

    testWidgets('To review, then Drawer should hold (no buttons), On shift '
        'and History, as the desk shows them', (tester) async {
      await openCash(tester);
      // John's short close (s-1) awaits a decision the owner may make.
      expect(find.byKey(const ValueKey('cash.toReview')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('review.approve.shift.s-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('review.reject.shift.s-1')), findsOne);
      await showInCash(tester, 'cash.hero');
      // The open shift's float, no cash taken yet.
      expect(text(tester, 'cash.now'), 'KES 1,000');
      expect(find.byKey(const ValueKey('cash.check')), findsNothing);
      expect(find.byKey(const ValueKey('cash.collect')), findsNothing);
      expect(find.text('Count drawer'), findsNothing);
      // Grace's open shift: 1,400 by M-Pesa; the 700 cash was voided.
      await showInCash(tester, 'cash.onShift');
      expect(text(tester, 'cash.onShift'), contains('Grace Akinyi'));
      expect(text(tester, 'cash.onShift.float'), 'KES 1,000');
      expect(text(tester, 'cash.onShift.cash'), 'KES 0');
      expect(text(tester, 'cash.onShift.mpesa'), 'KES 1,400');
      await showInCash(tester, 'cash.row.close.s-1');
      expect(
        text(tester, 'cash.row.close.s-1.needsReview'),
        contains('Needs review'),
      );
      await tapKey(tester, 'more.back');
      expect(find.byKey(const ValueKey('owner.more')), findsOneWidget);
    });

    testWidgets('Approve: the cloud’s record (this phone, audited), then '
        'History says "Approved by Amina · on the phone"', (tester) async {
      await openCash(tester);
      await tapKey(tester, 'review.approve.shift.s-1');
      final review = cloud.table('cash_reviews').single;
      expect(review['target_type'], 'shift');
      expect(review['target_id'], 's-1');
      expect(review['decision'], 'approved');
      expect(review['decided_by'], 'u-owner');
      expect(review['device_id'], 'phone-install-1');
      final audit = cloud.table('audit_log').last;
      expect(audit['action'], 'shift.review_approve');
      expect(audit['entity'], 'cash_reviews');
      expect(find.byKey(const ValueKey('cash.toReview')), findsNothing);
      await showInCash(tester, 'cash.row.close.s-1');
      await tapKey(tester, 'cash.row.close.s-1');
      expect(
        text(tester, 'cash.row.close.s-1.decision'),
        'Approved by Amina · on the phone',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reject needs a reason; then the reason is the cloud’s', (
      tester,
    ) async {
      await openCash(tester);
      await tapKey(tester, 'review.reject.shift.s-1');
      await tapKey(tester, 'review.reason.reject');
      expect(find.byKey(const ValueKey('review.rejectDialog')), findsOne);
      expect(cloud.table('cash_reviews'), isEmpty);
      await enterKey(tester, 'review.reason', 'Count it again with Grace');
      await tapKey(tester, 'review.reason.reject');
      final review = cloud.table('cash_reviews').single;
      expect(review['decision'], 'rejected');
      expect(review['reason'], 'Count it again with Grace');
      expect(cloud.table('audit_log').last['action'], 'shift.review_reject');
    });

    testWidgets('offline: deciding says it needs internet, then the figures '
        'stay marked offline and the buttons wait', (tester) async {
      await openCash(tester);
      cloud.offline = true;
      await tapKey(tester, 'review.approve.shift.s-1');
      expect(
        text(tester, 'review.error.shift.s-1'),
        'Deciding needs an internet connection.',
      );
      await reveal(tester, 'owner.cash.offline', 'owner.cash', up: true);
      expect(
        text(tester, 'owner.cash.offline'),
        'No internet. Showing what was loaded at 09:30.',
      );
      expect(text(tester, 'review.offline.shift.s-1'), 'Needs internet');
      final approve = tester.widget<AppButton>(
        find.byKey(const ValueKey('review.approve.shift.s-1')),
      );
      expect(approve.onPressed, isNull);
      expect(cloud.table('cash_reviews'), isEmpty);
    });

    testWidgets('decided at the desk first: the card says by whom; a pull '
        'shows the decision', (tester) async {
      await openCash(tester);
      cloud.table('cash_reviews').add({
        'id': 'cr-1',
        'target_type': 'shift',
        'target_id': 's-1',
        'decision': 'approved',
        'reason': null,
        'decided_by': 'u-sup',
        'decided_at': now
            .subtract(const Duration(minutes: 5))
            .toIso8601String(),
        'device_id': 'dev-1',
      });
      await tapKey(tester, 'review.approve.shift.s-1');
      expect(
        text(tester, 'review.error.shift.s-1'),
        startsWith('Already decided by Grace'),
      );
      expect(cloud.table('cash_reviews'), hasLength(1));
      // To the top, then pull.
      await tester.drag(
        find.byKey(const ValueKey('owner.cash')),
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();
      await tester.fling(
        find.byKey(const ValueKey('owner.cash')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cash.toReview')), findsNothing);
      await showInCash(tester, 'cash.row.close.s-1');
      await tapKey(tester, 'cash.row.close.s-1');
      expect(text(tester, 'cash.row.close.s-1.decision'), 'Approved by Grace');
    });

    testWidgets('a failure that isn’t the network: "Cash couldn’t be '
        'loaded." and Try again', (tester) async {
      await open(tester, '');
      cloud.refuseWith = 'PGRST301 JWT expired at 2026-10-24';
      await tapKey(tester, 'owner.more.cash');
      expect(text(tester, 'owner.cash.problem'), 'Cash couldn’t be loaded.');
      expect(find.textContaining('PGRST301'), findsNothing);
      cloud.refuseWith = null;
      await tapKey(tester, 'owner.cash.retry');
      expect(find.byKey(const ValueKey('cash.hero')), findsOneWidget);
    });
  });

  group('Today opens Cash at the entry', () {
    testWidgets('"Shift short" opens Cash with that close expanded', (
      tester,
    ) async {
      await pumpOwnerApp(tester, cloud, clock);
      await tapKey(tester, 'today.attention.short.s-1');
      expect(find.byKey(const ValueKey('owner.cash')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('cash.row.close.s-1.detail')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Cash review rejected" opens Cash with it expanded', (
      tester,
    ) async {
      cloud.table('cash_reviews').add({
        'id': 'cr-1',
        'target_type': 'shift',
        'target_id': 's-1',
        'decision': 'rejected',
        'reason': 'Count it again with me',
        'decided_by': 'u-sup',
        'decided_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
        'device_id': 'dev-1',
      });
      await pumpOwnerApp(tester, cloud, clock);
      await tapKey(tester, 'today.attention.rejected.s-1');
      expect(
        find.byKey(const ValueKey('cash.row.close.s-1.detail')),
        findsOneWidget,
      );
      expect(
        text(tester, 'cash.row.close.s-1.decision'),
        'Rejected by Grace: Count it again with me',
      );
    });
  });

  testWidgets('Audit trail: newest first, in words, where; details only '
      'without guest data; filters', (tester) async {
    await open(tester, 'audit');
    expect(text(tester, 'audit.entry.0'), contains('Voided a record'));
    expect(
      text(tester, 'audit.entry.0.detail'),
      'Payment voided · “Wrong bed”',
    );
    expect(text(tester, 'audit.entry.1.detail'), 'KES 1,400 · Waiting');
    expect(text(tester, 'audit.entry.2.detail'), 'Deluxe: KES 650 → KES 700');
    expect(
      text(tester, 'audit.entry.2.who'),
      'Amina Owner · on the phone · today 09:00',
    );
    expect(text(tester, 'audit.entry.3'), contains('Registered a guest'));
    expect(find.byKey(const ValueKey('audit.entry.3.detail')), findsNothing);
    expect(find.textContaining('+2567'), findsNothing);
    expect(
      text(tester, 'audit.entry.4.who'),
      'John Otieno · on the desk · today 08:40',
    );

    await tapKey(tester, 'audit.kind.prices');
    expect(text(tester, 'audit.entry.0'), contains('Changed a price'));
    expect(find.byKey(const ValueKey('audit.entry.1')), findsNothing);
    await tapKey(tester, 'audit.kind.all');
    await tapKey(tester, 'audit.person');
    await tester.tap(find.text('John Otieno').last);
    await tester.pumpAndSettle();
    expect(text(tester, 'audit.entry.0'), contains('Asked for a refund'));
    expect(find.textContaining('The latest 200'), findsNothing);
  });

  testWidgets('Staff: everyone, roles, who is disabled', (tester) async {
    await open(tester, 'staff');
    expect(text(tester, 'owner.staff.owner'), contains('Owner · owner'));
    expect(
      text(tester, 'owner.staff.peter'),
      contains('Receptionist · peter · Disabled'),
    );
    expect(find.textContaining('Adding staff'), findsNothing);
  });

  group('Change password', () {
    Future<void> fill(
      WidgetTester tester,
      String current,
      String next, [
      String? repeat,
    ]) async {
      await enterKey(tester, 'ownerPassword.current', current);
      await enterKey(tester, 'ownerPassword.new', next);
      await enterKey(tester, 'ownerPassword.repeat', repeat ?? next);
      await tapKey(tester, 'ownerPassword.save');
    }

    Future<void> openPassword(WidgetTester tester, {Size size = phone}) async {
      await pumpOwnerApp(tester, cloud, clock, size: size);
      await tapKey(tester, 'owner.nav.more');
      await tapKey(tester, 'owner.more.password');
    }

    testWidgets('recorded first, then set, then the other sessions ended', (
      tester,
    ) async {
      await openPassword(tester);
      await fill(tester, testOwner.password, 'set-on-phone-1');
      expect(find.text('Password changed.'), findsOneWidget);
      expect(cloud.password, 'set-on-phone-1');
      expect(cloud.passwordSteps, ['verify', 'update', 'signOutOthers']);
      final rpcs = [for (final (name, _) in cloud.calls) name];
      expect(rpcs.indexOf('record_password_change'), greaterThan(-1));
      expect(cloud.table('owner_password_changes'), hasLength(1));
      expect(cloud.table('audit_log').last['action'], 'user.change_password');
    });

    testWidgets('wrong current, too short, not repeated, offline: refused, '
        'nothing recorded', (tester) async {
      await openPassword(tester);
      await fill(tester, 'not-it-at-all', 'set-on-phone-1');
      expect(
        text(tester, 'ownerPassword.problem'),
        'That isn’t your current password.',
      );
      await fill(tester, testOwner.password, 'short');
      expect(text(tester, 'ownerPassword.problem'), 'At least 8 characters');
      await fill(tester, testOwner.password, 'set-on-phone-1', 'other-1234');
      expect(
        text(tester, 'ownerPassword.problem'),
        'The new passwords don’t match.',
      );
      cloud.offline = true;
      await fill(tester, testOwner.password, 'set-on-phone-1');
      expect(
        text(tester, 'ownerPassword.problem'),
        'Changing your password needs an internet connection.',
      );
      expect(cloud.table('owner_password_changes'), isEmpty);
      expect(cloud.password, testOwner.password);
    });

    testWidgets('recorded, but setting it fails: the error, the password '
        'unchanged, and trying again works', (tester) async {
      await openPassword(tester);
      cloud.failPasswordUpdate = true;
      await fill(tester, testOwner.password, 'set-on-phone-1');
      expect(
        text(tester, 'ownerPassword.problem'),
        startsWith('The new password wasn’t saved'),
      );
      expect(cloud.table('owner_password_changes'), hasLength(1));
      expect(cloud.password, testOwner.password);
      await fill(tester, testOwner.password, 'set-on-phone-1');
      expect(cloud.password, 'set-on-phone-1');
    });
  });

  group('fits a phone, text ×1 and ×1.5, nothing under 12 px', () {
    for (final size in [smallPhone, phone]) {
      for (final scale in [1.0, 1.5]) {
        final label = '${size.width.toInt()}×${size.height.toInt()} ×$scale';
        testWidgets('$label: More, Cash, Audit trail, Staff, Change password', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await open(tester, '', size: size);
          expectNoTinyText(tester, '$label more');
          await tapKey(tester, 'owner.more.cash');
          await tapKey(tester, 'review.reject.shift.s-1');
          expectNoTinyText(tester, '$label reject');
          await tapKey(tester, 'review.reason.cancel');
          for (final key in [
            'cash.toReview',
            'cash.hero',
            'cash.onShift',
            'cash.row.close.s-1',
          ]) {
            await reveal(tester, key, 'owner.cash');
            expectNoTinyText(tester, '$label $key');
          }
          await tapKey(tester, 'cash.row.close.s-1');
          await reveal(tester, 'cash.row.close.s-1.detail', 'owner.cash');
          expectNoTinyText(tester, '$label history detail');
          await tester.drag(
            find.byKey(const ValueKey('owner.cash')),
            const Offset(0, -4000),
          );
          await tester.pumpAndSettle();
          await tapKey(tester, 'more.back');
          await tapKey(tester, 'owner.more.audit');
          await tapKey(tester, 'audit.kind.money');
          await tester.drag(
            find.byKey(const ValueKey('owner.audit')),
            const Offset(0, -2000),
          );
          await tester.pumpAndSettle();
          expectNoTinyText(tester, '$label audit');
          await tapKey(tester, 'more.back');
          await tapKey(tester, 'owner.more.staff');
          expectNoTinyText(tester, '$label staff');
          await tapKey(tester, 'more.back');
          await tapKey(tester, 'owner.more.password');
          await reveal(tester, 'ownerPassword.save', 'owner.password');
          await tapKey(tester, 'ownerPassword.save');
          // Any overflow fails the test on its own.
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
