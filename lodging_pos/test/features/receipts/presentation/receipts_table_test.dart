import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/clock_time.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/features/guests/domain/guest.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/stays/data/check_in_repository.dart';
import 'package:lodging_pos/features/stays/domain/check_in.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';
import 'package:lodging_pos/features/voids/data/voids_repository.dart';

import '../../../helpers/fixtures.dart';

/// The Receipts table (v2 PR 8a, brief "Receipts and voids (PR 8)").
void main() {
  late TestEnv env;
  late UserAccount supervisor;
  late UserAccount desk;
  late List<CheckInResult> saved;

  /// [count] receipts, a minute apart: R-000001 is the oldest.
  Future<void> receipts(int count) async {
    final rooms = RoomsRepository(env.db, env.audit);
    saved = [];
    for (var n = 0; n * 2 < count; n++) {
      final room = await rooms.createRoom(
        supervisor,
        NewRoom(
          number: '${100 + n}',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      for (final (i, bed) in room.beds.indexed) {
        if (saved.length == count) break;
        final g = await env.guests.register(
          desk,
          GuestForm(
            fullName: 'Guest ${saved.length + 1}',
            phone: '0722${(n * 10 + i).toString().padLeft(6, '0')}',
            idType: null,
            idNumber: '',
          ),
        );
        env.clock.advance(const Duration(minutes: 1));
        saved.add(
          await env.checkIns.checkIn(
            desk,
            CheckInRequest(
              guest: ReturningGuest(g.id),
              method: saved.length.isEven
                  ? PaymentMethod.cash
                  : PaymentMethod.paybill,
              mpesaCode: saved.length.isEven
                  ? null
                  : 'QJK7H2LM${saved.length.toString().padLeft(2, '0')}',
              shown: quoteCheckIn(
                checkInAt: env.clock.now(),
                nights: 1,
                checkout: const ClockTime(10, 0),
                beds: [
                  LetBed(
                    bedId: bed.id,
                    categoryId: bed.categoryId,
                    categoryName: bed.categoryName,
                    pricePerNight: bed.pricePerNight,
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
  }

  setUp(() async {
    env = TestEnv(); // Wed 14 Oct 22:00 Nairobi
    supervisor = await env.createFirstSupervisor(testSetup);
    desk = await env.addReceptionist('desk');
    await env.openShift(desk, startingCash: 0);
  });
  tearDown(() => env.close());

  Future<ProviderContainer> open(
    WidgetTester tester, {
    String user = 'desk',
    String password = 'desk-pass',
    Size size = deskSize,
  }) async {
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, user, password);
    if (user == 'desk') await tapKey(tester, 'shift.continue');
    await tapNav(tester, Routes.receipts);
    expect(locationOf(app), Routes.receipts);
    return app;
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  List<String> rows(WidgetTester tester) => [
    for (final e
        in find
            .byWidgetPredicate(
              (w) =>
                  w is InkWell &&
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith(
                    'receipts.item.',
                  ),
            )
            .evaluate())
      (e.widget.key! as ValueKey<String>).value.substring(
        'receipts.item.'.length,
      ),
  ];

  testWidgets('a full-width table, newest first, no page title; every '
      'column', (tester) async {
    await receipts(2);
    await open(tester);
    expect(rows(tester), ['R-000002', 'R-000001']);
    for (final h in ['Receipt', 'Guest', 'Bed', 'Method', 'Amount', 'Time']) {
      expect(find.text(h), findsOneWidget, reason: h);
    }
    expect(find.text('Guest 2'), findsOneWidget);
    expect(find.textContaining('0722 ••• '), findsWidgets);
    expect(find.text('Wed 14 Oct 22:02'), findsOneWidget);
    expect(find.text('M-Pesa'), findsOneWidget);
    expect(find.textContaining('Showing up to'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Print prints straight from the row: "Print", then "Print '
      'copy"; a cancelled dialog counts nothing', (tester) async {
    await receipts(2);
    await open(tester);
    Finder label(String text) => find.descendant(
      of: find.byKey(const ValueKey('receipts.print.R-000001')),
      matching: find.text(text),
    );
    expect(label('Print'), findsOneWidget);
    env.receiptOutput.printResult = false;
    await tapKey(tester, 'receipts.print.R-000001');
    expect(env.receiptOutput.printed, isEmpty);
    expect(await env.auditFor('payment.print'), isEmpty);
    env.receiptOutput.printResult = true;
    await tapKey(tester, 'receipts.print.R-000001');
    expect(env.receiptOutput.printed, ['R-000001.pdf']);
    expect(label('Print copy'), findsOneWidget);
    await tapKey(tester, 'receipts.print.R-000001');
    expect(env.receiptOutput.printed.last, 'R-000001 COPY 1.pdf');
    // Printing from the row doesn't open the panel.
    expect(find.byKey(const ValueKey('receipts.panel')), findsNothing);
  });

  testWidgets('a row opens the receipt in the side panel, with Print and '
      'Save PDF; Esc closes it', (tester) async {
    await receipts(1);
    await open(tester);
    await tapKey(tester, 'receipts.item.R-000001');
    expect(find.byKey(const ValueKey('receipts.panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt.print')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt.save')), findsOneWidget);
    await tapKey(tester, 'receipts.panel.close');
    expect(find.byKey(const ValueKey('receipts.panel')), findsNothing);
  });

  testWidgets('the owner sees the table and opens receipts, but never '
      'prints: no Print column, no Print or Save PDF', (tester) async {
    await receipts(2);
    await open(tester, user: 'owner', password: 'owner-pass');
    expect(rows(tester), ['R-000002', 'R-000001']);
    expect(find.byKey(const ValueKey('receipts.print.R-000001')), findsNothing);
    expect(find.text('Print'), findsNothing);
    await tapKey(tester, 'receipts.item.R-000001');
    expect(find.byKey(const ValueKey('receipt.view')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt.print')), findsNothing);
    expect(find.byKey(const ValueKey('receipt.save')), findsNothing);
    expect(find.textContaining('later ones say COPY'), findsNothing);
  });

  testWidgets('a voided receipt: the red VOID pill, the amount muted', (
    tester,
  ) async {
    await receipts(2);
    await VoidsRepository(
      env.db,
      env.audit,
    ).voidPayment(supervisor, saved.first.paymentId, 'Duplicate');
    await open(tester);
    expect(
      find.byKey(const ValueKey('receipts.void.R-000001')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('receipts.void.R-000002')), findsNothing);
    Color? colourOf(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).style?.color;
    expect(
      colourOf('receipts.amount.R-000001'),
      isNot(colourOf('receipts.amount.R-000002')),
    );
  });

  testWidgets('below 1024 wide, Method and Time move under the guest', (
    tester,
  ) async {
    await receipts(2);
    await open(tester, size: const Size(768, 1024));
    expect(find.text('Method'), findsNothing);
    expect(find.text('Time'), findsNothing);
    expect(
      text(tester, 'receipts.meta.R-000002'),
      endsWith('M-Pesa · Wed 14 Oct 22:02'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('30 rows, then Show older; a search resets to the first '
      'page', (tester) async {
    await receipts(34);
    await open(tester);
    expect(rows(tester), hasLength(30));
    expect(rows(tester).first, 'R-000034');
    await tapKey(tester, 'receipts.showOlder');
    expect(rows(tester), hasLength(34));
    expect(rows(tester).last, 'R-000001');
    expect(find.byKey(const ValueKey('receipts.showOlder')), findsNothing);
    await enterKey(tester, 'receipts.search', '0722');
    await tester.pumpAndSettle();
    expect(rows(tester), hasLength(30));
    expect(find.byKey(const ValueKey('receipts.showOlder')), findsOneWidget);
  });

  testWidgets('/receipts?receipt=… opens that receipt in the side panel', (
    tester,
  ) async {
    await receipts(2);
    final app = await open(tester);
    app.read(routerProvider).go(Routes.receiptFor('', saved.first.paymentId));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('receipts.panel')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('receipts.panel')),
        matching: find.text('R-000001'),
      ),
      findsOneWidget,
    );
  });
}
