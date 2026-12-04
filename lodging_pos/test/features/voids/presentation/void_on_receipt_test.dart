import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/clock_time.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/features/guests/domain/guest.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/receipts/data/receipts_repository.dart';
import 'package:lodging_pos/features/receipts/domain/receipt.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';
import 'package:lodging_pos/features/stays/data/check_in_repository.dart';
import 'package:lodging_pos/features/stays/domain/check_in.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';
import 'package:lodging_pos/features/stays/presentation/bed_panel.dart';
import 'package:lodging_pos/features/voids/data/voids_repository.dart';

import '../../../helpers/fixtures.dart';

/// Void on the receipt (v2 PR 8b, brief "Receipts and voids (PR 8)").
void main() {
  late TestEnv env;
  late UserAccount supervisor;
  late UserAccount desk;
  late CheckInResult twoBeds; // Room 8, both beds, one payment (desk's)
  late CheckInResult solo; // Room 10 A (desk's): voided from the receipt
  late CheckInResult viaPanel; // Room 11 A (desk's): from the bed panel
  late CheckInResult refunded; // Room 12 A (desk's): a paid refund
  late String refundKey;
  late CheckInResult own; // Room 9 A: the supervisor's own
  late String deskShiftId;

  setUp(() async {
    env = TestEnv(); // Wed 14 Oct 22:00 Nairobi
    supervisor = await env.createFirstSupervisor(testSetup);
    desk = await env.addReceptionist('desk');
    final shifts = ShiftRepository(env.db, env.audit);
    deskShiftId = (await env.openShift(desk, startingCash: 0)).id;
    final rooms = RoomsRepository(env.db, env.audit);
    Future<RoomSummary> room(String n, {bool twoBeds = false}) =>
        rooms.createRoom(
          supervisor,
          NewRoom(
            number: n,
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.deluxe,
            bedBCategoryId: twoBeds ? SeedIds.comfort : null,
          ),
        );
    final peter = await env.guests.register(
      desk,
      const GuestForm(
        fullName: 'Peter Kamau',
        phone: '0711000111',
        idType: null,
        idNumber: '',
      ),
    );
    CheckInRequest request(List<BedSummary> beds, {int nights = 1}) =>
        CheckInRequest(
          guest: ReturningGuest(peter.id),
          method: PaymentMethod.cash,
          mpesaCode: null,
          shown: quoteCheckIn(
            checkInAt: env.clock.now(),
            nights: nights,
            checkout: const ClockTime(10, 0),
            beds: [
              for (final b in beds)
                LetBed(
                  bedId: b.id,
                  categoryId: b.categoryId,
                  categoryName: b.categoryName,
                  pricePerNight: b.pricePerNight,
                ),
            ],
          ),
        );
    Future<CheckInResult> checkIn(List<BedSummary> beds, {int nights = 1}) {
      env.clock.advance(const Duration(minutes: 1));
      return env.checkIns.checkIn(desk, request(beds, nights: nights));
    }

    twoBeds = await checkIn((await room('8', twoBeds: true)).beds);
    solo = await checkIn((await room('10')).beds);
    viaPanel = await checkIn((await room('11')).beds);
    refunded = await checkIn((await room('12')).beds, nights: 3);
    // A paid refund on room 12: request, the owner's approval, the payout.
    final stay12 =
        (await (env.db.select(env.db.stayCharges)
                  ..where((c) => c.paymentId.equals(refunded.paymentId)))
                .getSingle())
            .stayId;
    final refund = await env.audit.writeWithAudit(
      action: 'refund.request',
      userId: desk.id,
      body: (w) => w.insert(
        env.db.refunds,
        RefundsCompanion.insert(
          stayId: stay12,
          nights: 2,
          pricePerNight: 700,
          amount: 1400,
          requestedBy: desk.id,
          requestedAt: w.now,
        ),
      ),
    );
    await env.audit.writeWithAudit(
      action: 'refund.approve',
      userId: env.owner!.id,
      body: (w) => w.insert(
        env.db.refundDecisions,
        RefundDecisionsCompanion.insert(
          refundId: refund.id,
          decision: 'approved',
          decidedBy: env.owner!.id,
          decidedAt: w.now,
        ),
      ),
    );
    await env.audit.writeWithAudit(
      action: 'refund.pay',
      userId: desk.id,
      body: (w) => w.update(
        env.db.refunds,
        refund.id,
        RefundsCompanion(
          method: const Value('cash'),
          shiftId: Value(deskShiftId),
          paidBy: Value(desk.id),
          paidAt: Value(w.now),
          receiptNumber: const Value('R-000099'),
        ),
      ),
    );
    refundKey = refundReceiptKey(refund.id);
    // The desk's shift closes exact; the supervisor takes one of their own.
    await env.closeShiftWith(
      desk,
      deskShiftId,
      firstCount: (await shifts.expectedNow())!,
    );
    env.clock.advance(const Duration(minutes: 1));
    await env.openShift(supervisor);
    own = await env.checkIns.checkIn(
      supervisor,
      request((await room('9')).beds),
    );
    env.clock.advance(const Duration(minutes: 1));
  });
  tearDown(() => env.close());

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  /// Ends a test with the app torn down: the receipt panel's database
  /// streams close in that last frame and queue a zero-length timer.
  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  Future<ProviderContainer> signIn(
    WidgetTester tester, {
    String user = 'supervisor',
    String password = 'super-pass',
  }) async {
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, user, password);
    if (user == 'desk') await tapKey(tester, 'shift.submit');
    return app;
  }

  /// Opens [paymentId]'s receipt in the Receipts side panel.
  Future<void> openReceipt(
    WidgetTester tester,
    ProviderContainer app,
    String paymentId,
  ) async {
    app.read(routerProvider).go(Routes.receiptFor('', paymentId));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('receipts.panel')), findsOneWidget);
  }

  Future<List<VoidRow>> voids() => env.db.select(env.db.voids).get();

  group('who sees Void…', () {
    testWidgets('the supervisor and the owner (voidRecords)', (tester) async {
      final app = await signIn(tester);
      await openReceipt(tester, app, twoBeds.paymentId);
      expect(find.byKey(const ValueKey('receipt.voidOpen')), findsOneWidget);
      await done(tester);
    });

    testWidgets('the owner too', (tester) async {
      final app = await signIn(tester, user: 'owner', password: 'owner-pass');
      await openReceipt(tester, app, twoBeds.paymentId);
      expect(find.byKey(const ValueKey('receipt.voidOpen')), findsOneWidget);
      await done(tester);
    });

    testWidgets('a receptionist: no button, no line, no dialog, no route', (
      tester,
    ) async {
      // The supervisor's shift closes, so she can open hers.
      final shifts = ShiftRepository(env.db, env.audit);
      await env.closeShiftWith(
        supervisor,
        (await shifts.openShiftOnThisDevice())!.id,
        firstCount: (await shifts.expectedNow())!,
      );
      final app = await signIn(tester, user: 'desk', password: 'desk-pass');
      await openReceipt(tester, app, twoBeds.paymentId);
      expect(find.byKey(const ValueKey('receipt.voidOpen')), findsNothing);
      expect(find.byKey(const ValueKey('void.dialog')), findsNothing);
      await tapKey(tester, 'receipts.panel.close');
      await openReceipt(tester, app, refundKey);
      expect(find.byKey(const ValueKey('receipt.refundNoVoid')), findsNothing);
      expect(find.textContaining('voided'), findsNothing);
      // The old page's route leads to Receipts, which has no void for her.
      app.read(routerProvider).go(Routes.voids);
      await tester.pumpAndSettle();
      expect(locationOf(app), Routes.receipts);
      expect(find.byKey(const ValueKey('receipt.voidOpen')), findsNothing);
      await done(tester);
    });

    testWidgets('never your own record: both refused, with today’s reason', (
      tester,
    ) async {
      final app = await signIn(tester);
      await openReceipt(tester, app, own.paymentId);
      await tapKey(tester, 'receipt.voidOpen');
      expect(
        text(tester, 'void.option.payment.blocked'),
        'You took ${own.receiptNumber} yourself, so someone else must void '
        'it.',
      );
      expect(
        text(tester, 'void.option.stay.blocked'),
        'You checked Room 9 · Bed A in yourself, so someone else must void '
        'it.',
      );
      await tapKey(tester, 'void.option.payment');
      expect(find.byKey(const ValueKey('void.confirm')), findsNothing);
      expect(await voids(), isEmpty);
      await done(tester);
    });
  });

  group('the dialog', () {
    testWidgets('both possible: the choice; the reason is required (200 at '
        'most, helper and counter); the VOID box then says "Payment voided"', (
      tester,
    ) async {
      final app = await signIn(tester);
      await openReceipt(tester, app, twoBeds.paymentId);
      await tapKey(tester, 'receipt.voidOpen');
      expect(find.text('This payment'), findsOneWidget);
      expect(find.text('The whole stay'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('void.option.payment.help')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('void.option.stay.help')),
        findsOneWidget,
      );

      await tapKey(tester, 'void.option.payment');
      expect(find.text('Void this payment?'), findsOneWidget);
      expect(
        text(tester, 'void.summary'),
        startsWith('Voids ${twoBeds.receiptNumber} (KES 1,300).'),
      );
      expect(
        find.text('It can’t be undone. The owner sees it with your reason.'),
        findsOneWidget,
      );
      expect(find.text('At most 200 characters'), findsOneWidget);
      expect(find.text('0/200'), findsOneWidget);
      await tapKey(tester, 'void.confirm');
      expect(find.text('Say why it is being voided.'), findsOneWidget);
      await enterKey(tester, 'void.reason', 'z' * 201);
      await tester.pump();
      expect(find.text('201/200'), findsOneWidget);
      await tapKey(tester, 'void.confirm');
      expect(find.text('Keep the reason to 200 characters.'), findsOneWidget);
      expect(await voids(), isEmpty);
      // Back to the choice, then on.
      await tapKey(tester, 'void.back');
      await tapKey(tester, 'void.option.payment');
      await enterKey(tester, 'void.reason', 'Was M-Pesa, not cash');
      await tapKey(tester, 'void.confirm');

      expect(find.byKey(const ValueKey('void.dialog')), findsNothing);
      expect(
        text(tester, 'receipt.voidLine'),
        'Payment voided Wed 14 Oct 2026, 22:06 by Grace Supervisor: Was '
        'M-Pesa, not cash',
      );
      expect([for (final v in await voids()) v.targetType], ['payment']);
      await done(tester);
    });

    testWidgets('only one possible: straight to it (the voided payment’s '
        'stay)', (tester) async {
      await VoidsRepository(
        env.db,
        env.audit,
      ).voidPayment(supervisor, twoBeds.paymentId, 'Was M-Pesa');
      final app = await signIn(tester);
      await openReceipt(tester, app, twoBeds.paymentId);
      await tapKey(tester, 'receipt.voidOpen');
      expect(find.text('Void this stay?'), findsOneWidget);
      expect(find.byKey(const ValueKey('void.back')), findsNothing);
      expect(find.byKey(const ValueKey('void.option.payment')), findsNothing);
      // A two-bed receipt: both beds, even with the payment voided (brief,
      // 3 Dec).
      expect(
        text(tester, 'void.summary'),
        'Voids Room 8 · Beds A and B. Both become available and need '
        'cleaning.',
      );
      await enterKey(tester, 'void.reason', 'Wrong guest');
      await tapKey(tester, 'void.confirm');
      await _expectRoom8Voided(env);
      await done(tester);
    });

    testWidgets('a two-bed booking whose payment was voided: "Void this '
        'stay" from Bed B’s panel voids both beds too', (tester) async {
      await VoidsRepository(
        env.db,
        env.audit,
      ).voidPayment(supervisor, twoBeds.paymentId, 'Was M-Pesa');
      await signIn(tester);
      await tapKey(tester, 'board.bed.8B');
      await tapKey(tester, 'panel.void');
      await enterKey(tester, 'panel.voidReason', 'Wrong guest');
      await tapKey(tester, 'panel.voidConfirm');
      await _expectRoom8Voided(env);
      await done(tester);
    });

    testWidgets('a stay with a refund: both refused with today’s reason', (
      tester,
    ) async {
      final app = await signIn(tester);
      await openReceipt(tester, app, refunded.paymentId);
      await tapKey(tester, 'receipt.voidOpen');
      for (final key in [
        'void.option.payment.blocked',
        'void.option.stay.blocked',
      ]) {
        expect(text(tester, key), contains('has a refund'), reason: key);
      }
      await done(tester);
    });

    testWidgets('all voided: no Void… at all (a voided receipt can’t be '
        'voided again)', (tester) async {
      await VoidsRepository(
        env.db,
        env.audit,
      ).voidStay(supervisor, (await _stayOf(env, solo)), 'Wrong bed');
      final app = await signIn(tester);
      await openReceipt(tester, app, solo.paymentId);
      expect(find.byKey(const ValueKey('receipt.voidOpen')), findsNothing);
      expect(text(tester, 'receipt.voidLine'), startsWith('Stay voided '));
      await done(tester);
    });
  });

  testWidgets('one write path: the receipt’s "The whole stay" and the bed '
      'panel’s "Void this stay" write the same rows and audit entries; both '
      'beds go to To clean', (tester) async {
    final app = await signIn(tester);
    // Room 10 A from the receipt.
    await openReceipt(tester, app, solo.paymentId);
    await tapKey(tester, 'receipt.voidOpen');
    await tapKey(tester, 'void.option.stay');
    await enterKey(tester, 'void.reason', 'Wrong bed');
    await tapKey(tester, 'void.confirm');
    await tapKey(tester, 'receipts.panel.close');
    // Room 11 A from the bed panel.
    await tapNav(tester, Routes.home);
    await tapKey(tester, 'board.bed.11A');
    await tapKey(tester, 'panel.void');
    await enterKey(tester, 'panel.voidReason', 'Wrong bed');
    await tapKey(tester, 'panel.voidConfirm');

    Future<List<String>> shape(CheckInResult r) async {
      final stayId = await _stayOf(env, r);
      final rows = [
        for (final v in await voids())
          if (v.targetId == stayId || v.targetId == r.paymentId)
            '${v.targetType}:${v.reason}',
      ]..sort();
      final ops = {
        for (final a in await (env.db.select(
          env.db.auditLog,
        )..where((a) => a.action.equals('void.create'))).get())
          if (jsonDecode(a.afterJson) case {'target_id': final id}
              when id == stayId || id == r.paymentId)
            a.operationId,
      };
      final entries = [
        for (final a in await env.db.select(env.db.auditLog).get())
          if (ops.contains(a.operationId)) '${a.action} ${a.entity}',
      ]..sort();
      return [...rows, '|', ...entries];
    }

    final fromReceipt = await shape(solo);
    final fromPanel = await shape(viaPanel);
    expect(fromReceipt, fromPanel);
    expect(fromReceipt, containsAll(['payment:Wrong bed', 'stay:Wrong bed']));
    for (final label in ['10', '11']) {
      final room = (await env.db.select(env.db.rooms).get()).firstWhere(
        (r) => r.roomNumber == label,
      );
      final bed = (await (env.db.select(
        env.db.beds,
      )..where((b) => b.roomId.equals(room.id))).get()).single;
      expect(bed.cleanliness, 'not_cleaned', reason: 'Room $label');
    }
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('a REFUND receipt: no Void…, the line only', (tester) async {
    final app = await signIn(tester);
    await openReceipt(tester, app, refundKey);
    expect(find.byKey(const ValueKey('receipt.voidOpen')), findsNothing);
    expect(
      text(tester, 'receipt.refundNoVoid'),
      'Refund payouts can’t be voided here. Write the correction in the '
      'corrections book.',
    );
    await done(tester);
  });

  testWidgets('the Receipts table tags rows "Void" and "Refund": words, the '
      'same case and size (12 px), inline after the number; refunds read '
      '"−KES 1,400" (brief, 3 Dec)', (tester) async {
    await VoidsRepository(
      env.db,
      env.audit,
    ).voidPayment(supervisor, solo.paymentId, 'Duplicate');
    await signIn(tester);
    await tapNav(tester, Routes.receipts);
    for (final (key, number, words) in [
      ('receipts.refund.R-000099', 'R-000099', 'Refund'),
      ('receipts.void.${solo.receiptNumber}', solo.receiptNumber, 'Void'),
    ]) {
      final tag = find.byKey(ValueKey(key));
      expect(tag, findsOneWidget, reason: key);
      final label = tester.widget<Text>(
        find.descendant(of: tag, matching: find.byType(Text)),
      );
      expect(label.data, words);
      expect(label.style!.fontSize, 12, reason: key);
      // Inline: on the number's line, just after it.
      final numberRect = tester.getRect(
        find.descendant(
          of: find.byKey(ValueKey('receipts.item.$number')),
          matching: find.text(number),
        ),
      );
      final tagRect = tester.getRect(tag);
      expect(tagRect.left, greaterThan(numberRect.right), reason: key);
      expect(
        (tagRect.center.dy - numberRect.center.dy).abs(),
        lessThan(2),
        reason: '$key on the number’s line',
      );
    }
    // A refund's amount: a real minus sign (U+2212) before KES.
    expect(text(tester, 'receipts.amount.R-000099'), '−KES 1,400');
    expect(
      find.byKey(ValueKey('receipts.refund.${solo.receiptNumber}')),
      findsNothing,
    );
    await done(tester);
  });

  testWidgets('a reprint of the voided receipt: the PDF names it VOID, with '
      'the same "Stay voided …" line as the screen', (tester) async {
    await VoidsRepository(
      env.db,
      env.audit,
    ).voidStay(supervisor, await _stayOf(env, solo), 'Wrong bed');
    final app = await signIn(tester);
    await openReceipt(tester, app, solo.paymentId);
    final onScreen = text(tester, 'receipt.voidLine');
    expect(onScreen, startsWith('Stay voided '));
    await tapKey(tester, 'receipt.print');
    expect(env.receiptOutput.printed.single, '${solo.receiptNumber} VOID.pdf');
    // The PDF is built from the same Receipt.voidLine the screen shows.
    final r = await ReceiptsRepository(
      env.db,
      env.audit,
    ).receipt(solo.paymentId);
    expect(r.voidLine, onScreen);
    expect(
      latin1.decode(env.receiptOutput.lastPdf!),
      contains('${solo.receiptNumber} VOID'),
    );
    await done(tester);
  });

  testWidgets('knock-on: Cash shows the void beside the closed shift; its '
      'figures never change', (tester) async {
    final before = await (env.db.select(
      env.db.shifts,
    )..where((s) => s.id.equals(deskShiftId))).getSingle();
    final app = await signIn(tester);
    await openReceipt(tester, app, twoBeds.paymentId);
    await tapKey(tester, 'receipt.voidOpen');
    await tapKey(tester, 'void.option.payment');
    await enterKey(tester, 'void.reason', 'Duplicate');
    await tapKey(tester, 'void.confirm');
    await tapKey(tester, 'receipts.panel.close');
    await tapNav(tester, Routes.cash);
    await tapKey(tester, 'cash.row.close.$deskShiftId');
    expect(
      find.descendant(
        of: find.byKey(ValueKey('cash.row.close.$deskShiftId.detail')),
        matching: find.text('Voided after close'),
      ),
      findsOneWidget,
    );
    final after = await (env.db.select(
      env.db.shifts,
    )..where((s) => s.id.equals(deskShiftId))).getSingle();
    expect(
      (after.expectedCash, after.countedCash, after.variance),
      (before.expectedCash, before.countedCash, before.variance),
    );
    await done(tester);
  });

  testWidgets('the owner’s Today: "no money behind the nights" opens that '
      'receipt', (tester) async {
    await VoidsRepository(
      env.db,
      env.audit,
    ).voidPayment(supervisor, solo.paymentId, 'Was M-Pesa');
    final app = await signIn(tester, user: 'owner', password: 'owner-pass');
    expect(locationOf(app), Routes.today);
    await tapKey(tester, 'today.attention.unpaid.${await _stayOf(env, solo)}');
    expect(locationOf(app), Routes.receipts);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('receipts.panel')),
        matching: find.text(solo.receiptNumber),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('receipt.voidOpen')), findsOneWidget);
    await done(tester);
  });

  testWidgets('bed panel receipt rows: 44 px, focusable, open the receipt; '
      'Back or Esc returns to the row', (tester) async {
    await signIn(tester);
    await tapKey(tester, 'board.bed.10A');
    final row = find.byKey(ValueKey('panel.receipt.${solo.receiptNumber}'));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    await tapKey(tester, 'panel.receipt.${solo.receiptNumber}');
    expect(find.byKey(const ValueKey('panel.receiptView')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt.view')), findsOneWidget);
    await tapKey(tester, 'panel.backToBed');
    expect(find.byKey(const ValueKey('panel.receiptView')), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'receipt ${solo.paymentId}',
    );
    // Esc from the receipt goes back too, the panel still open.
    await tapKey(tester, 'panel.receipt.${solo.receiptNumber}');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel.receiptView')), findsNothing);
    expect(row, findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'receipt ${solo.paymentId}',
    );
    await done(tester);
  });

  testWidgets('the receipt panel is the bed panel’s slide-over: the window’s '
      'right edge, full height under the top bar, the scrim over the whole '
      'page (brief, 3 Dec)', (tester) async {
    final app = await signIn(tester);
    final window = tester.view.physicalSize / tester.view.devicePixelRatio;
    final barBottom = tester
        .getRect(find.byKey(const ValueKey('shell.topBar')))
        .bottom;
    void expectSlideOver(Finder panel, String what) {
      final r = tester.getRect(panel);
      expect(r.right, window.width, reason: '$what: the right edge');
      expect(r.top, barBottom, reason: '$what: under the top bar');
      expect(r.bottom, window.height, reason: '$what: full height');
      final scrim = tester.getRect(find.byType(ModalBarrier).last);
      expect(
        (scrim.left, scrim.right, scrim.top, scrim.bottom),
        (0.0, window.width, barBottom, window.height),
        reason: '$what: the scrim over the whole page',
      );
    }

    await openReceipt(tester, app, twoBeds.paymentId);
    expectSlideOver(find.byKey(const ValueKey('receipts.panel')), 'receipt');
    await tapKey(tester, 'receipts.panel.close');
    await tapNav(tester, Routes.home);
    await tapKey(tester, 'board.bed.10A');
    expectSlideOver(find.byType(BedPanel), 'bed panel');
    await done(tester);
  });

  testWidgets('Void… sits under the receipt, at the panel’s foot, away from '
      'Print: in Receipts and in the bed panel (review, 4 Dec)', (
    tester,
  ) async {
    void expectUnderReceipt(String where) {
      final voidTop = tester
          .getRect(find.byKey(const ValueKey('receipt.voidOpen')))
          .top;
      final receipt = tester.getRect(
        find.byKey(const ValueKey('receipt.view')),
      );
      final print = tester.getRect(find.byKey(const ValueKey('receipt.print')));
      expect(voidTop, greaterThan(receipt.bottom), reason: where);
      expect(voidTop, greaterThan(print.bottom), reason: where);
    }

    final app = await signIn(tester);
    await openReceipt(tester, app, twoBeds.paymentId);
    expectUnderReceipt('Receipts');
    await tapKey(tester, 'receipts.panel.close');
    await tapNav(tester, Routes.home);
    await tapKey(tester, 'board.bed.10A');
    await tapKey(tester, 'panel.receipt.${solo.receiptNumber}');
    expectUnderReceipt('bed panel');
    await done(tester);
  });

  testWidgets('removed: no Voids, no More ▾; /voids goes to Receipts', (
    tester,
  ) async {
    final app = await signIn(tester);
    expect(find.byKey(const ValueKey('nav.${Routes.voids}')), findsNothing);
    expect(find.byKey(const ValueKey('nav.group.more')), findsNothing);
    app.read(routerProvider).go(Routes.voids);
    await tester.pumpAndSettle();
    expect(locationOf(app), Routes.receipts);
    await done(tester);
  });
}

/// Room 8's two stays are voided and closed; both beds need cleaning.
Future<void> _expectRoom8Voided(TestEnv env) async {
  final room = (await env.db.select(env.db.rooms).get()).firstWhere(
    (r) => r.roomNumber == '8',
  );
  final beds = await (env.db.select(
    env.db.beds,
  )..where((b) => b.roomId.equals(room.id))).get();
  expect(beds, hasLength(2));
  final stays = await (env.db.select(
    env.db.stays,
  )..where((s) => s.bedId.isIn([for (final b in beds) b.id]))).get();
  final voided = {
    for (final v in await env.db.select(env.db.voids).get())
      if (v.targetType == 'stay') v.targetId,
  };
  for (final s in stays) {
    expect(voided, contains(s.id), reason: 'Bed ${s.bedLabel} voided');
    expect(s.status, 'closed', reason: 'Bed ${s.bedLabel} closed');
  }
  for (final b in beds) {
    expect(b.cleanliness, 'not_cleaned', reason: 'Bed ${b.label}');
  }
}

/// The stay [r] paid for (one bed).
Future<String> _stayOf(TestEnv env, CheckInResult r) async =>
    (await (env.db.select(
      env.db.stayCharges,
    )..where((c) => c.paymentId.equals(r.paymentId))).get()).first.stayId;
