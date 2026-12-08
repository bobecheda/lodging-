import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/audit/audit_writer.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/sync/desk_secret_store.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/features/bed_board/data/bed_board_repository.dart';
import 'package:lodging_pos/features/bed_board/domain/bed_board.dart';
import 'package:lodging_pos/features/dashboard/data/dashboard_repository.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/owner_app/data/owner_cash_repository.dart';
import 'package:lodging_pos/features/owner_app/data/owner_reports_repository.dart';
import 'package:lodging_pos/features/owner_app/data/owner_today_repository.dart';
import 'package:lodging_pos/features/reports/domain/cash_staff.dart';
import 'package:lodging_pos/features/reports/domain/monthly_summary.dart';
import 'package:lodging_pos/features/reports/domain/occupancy_beds.dart';
import 'package:lodging_pos/features/reports/domain/report_month.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/cash_reviews_repository.dart';
import 'package:lodging_pos/features/shifts/data/drawer_repository.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';
import 'package:lodging_pos/features/shifts/domain/cash_page.dart';
import 'package:lodging_pos/features/shifts/domain/cash_review.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';

import '../../helpers/desk_report_rows.dart';
import '../../helpers/fake_cloud.dart';
import '../../helpers/fake_owner_cloud.dart';
import '../../helpers/fixtures.dart';

/// The phone's figures equal the desk's, exactly: the desk records real
/// stays, a refund paid out and voids, pushes them with the real sync
/// engine, and the phone reads the very rows it pushed.
void main() {
  late TestEnv env;
  late UserAccount owner;
  late UserAccount supervisor;
  late UserAccount desk;
  late RoomSummary room;

  setUp(() async {
    env = TestEnv();
    env.clock.set(nairobiInstant(2026, 9, 29, 19)); // Tue 29 Sep
    supervisor = await env.createFirstSupervisor(testSetup);
    owner = env.owner!;
    desk = await env.addReceptionist('desk');
    final rooms = RoomsRepository(env.db, env.audit);
    room = await rooms.createRoom(
      supervisor,
      const NewRoom(
        number: '5',
        floor: null,
        notes: null,
        bedACategoryId: SeedIds.deluxe, // 700
        bedBCategoryId: SeedIds.comfort, // 600
      ),
    );
  });
  tearDown(() => env.close());

  Future<void> write(
    String action,
    Future<void> Function(AuditedWrites w) body,
  ) => env.audit.writeWithAudit(action: action, userId: owner.id, body: body);

  Future<void> voidRow(String type, String id) => write(
    'void.create',
    (w) => w.insert(
      env.db.voids,
      VoidsCompanion.insert(
        targetType: type,
        targetId: id,
        reason: 'Entered twice',
        voidedBy: owner.id,
        voidedAt: env.clock.now(),
      ),
    ),
  );

  /// The housekeeper cleans [bedId] (no money, nothing sold).
  Future<void> clean(String bedId) => write(
    'bed.mark_clean',
    (w) => w.update(
      env.db.beds,
      bedId,
      const BedsCompanion(cleanliness: Value('clean')),
    ),
  );

  /// Every figure of Occupancy & beds, to compare phone and desk.
  String occupancyAll(OccupancyBedsReport r) => [
    [for (final d in r.days) (d.date, d.nights, d.percent, d.isToday)],
    (r.busiest, r.quietest),
    [for (final c in r.categories) (c.name, c.nights, c.percent)],
    (r.stays, r.averageNights),
    (r.overstays, r.overstayTotal, r.longestOverstay, r.longestOverstayBed),
    [for (final b in r.mostLet) (b.bed.name, b.bed.categoryName, b.nights)],
    [for (final b in r.leastLet) (b.bed.name, b.bed.categoryName, b.nights)],
  ].join(' | ');

  /// Every figure of Cash & staff, to compare phone and desk.
  String staffAll(CashStaffReport r) => [
    for (final p in r.people)
      (
        p.id,
        p.name,
        p.matchedFirstTime,
        p.matchedOnRecount,
        p.approved,
        p.rejected,
        p.waiting,
        p.short,
        p.over,
        p.voids,
        p.refundsRequested,
        p.refundsRequestedAmount,
        [
          for (final s in p.shifts)
            (s.shiftId, s.openedAt, s.expected, s.counted, s.resultLine),
        ],
      ),
    (
      r.drawer.checks,
      r.drawer.checksMatched,
      r.drawer.collections,
      r.drawer.start,
    ),
  ].join(' | ');

  Future<String> paymentOf(String stayId) async => (await (env.db.select(
    env.db.stayCharges,
  )..where((c) => c.stayId.equals(stayId))).get()).first.paymentId;

  test('Money, Today and Beds: phone and desk agree to the shilling', () async {
    final a = room.beds.first.id; // Deluxe
    final b = room.beds.last.id; // Comfort

    // A: 29 Sep, 4 nights across the month end (29, 30 Sep, 1, 2 Oct).
    await env.checkIn(a, by: desk, nights: 4);
    // B: 15 Oct, 3 nights; leaves on the 16th: 2 nights refunded, approved
    // and paid out at noon.
    env.clock.set(nairobiInstant(2026, 10, 3, 10)); // A's bed comes free
    final stayA = (await env.db.select(env.db.stays).getSingle()).id;
    await env.checkOut(stayA, by: desk);
    env.clock.set(nairobiInstant(2026, 10, 15, 19));
    final stayB = await env.checkIn(b, by: desk, nights: 3);
    env.clock.set(nairobiInstant(2026, 10, 16, 10, 30));
    await env.checkOut(stayB, by: desk);
    final refund = await env.db.select(env.db.refunds).getSingle();
    await write(
      'refund.approve',
      (w) => w.insert(
        env.db.refundDecisions,
        RefundDecisionsCompanion.insert(
          refundId: refund.id,
          decision: 'approved',
          decidedBy: owner.id,
          decidedAt: env.clock.now(),
        ),
      ),
    );
    env.clock.set(nairobiInstant(2026, 10, 16, 12));
    final shift = await ShiftRepository(
      env.db,
      env.audit,
    ).openShiftOnThisDevice();
    await env.audit.writeWithAudit(
      action: 'refund.pay',
      userId: desk.id,
      body: (w) => w.update(
        env.db.refunds,
        refund.id,
        RefundsCompanion(
          method: const Value('cash'),
          shiftId: Value(shift!.id),
          paidBy: Value(desk.id),
          paidAt: Value(env.clock.now()),
          receiptNumber: const Value('R-000099'),
        ),
      ),
    );
    // C: 20 Oct, 2 nights, entered by mistake: the stay and its payment
    // voided.
    env.clock.set(nairobiInstant(2026, 10, 20, 19));
    await clean(b);
    final stayC = await env.checkIn(b, by: desk, nights: 2);
    await voidRow('stay', stayC);
    await voidRow('payment', await paymentOf(stayC));
    // The bed is freed (its refund request moves no money).
    env.clock.set(nairobiInstant(2026, 10, 20, 19, 5));
    await env.checkOut(stayC, by: desk);
    // D: 21 Oct, 1 night, still in the bed on the 23rd: an overstay the
    // desk hasn't charged (the 22nd's night isn't sold).
    env.clock.set(nairobiInstant(2026, 10, 21, 19));
    await clean(a);
    await env.checkIn(a, by: desk, nights: 1);
    final now = nairobiInstant(2026, 10, 23, 9, 30);
    env.clock.set(now);

    // The desk pushes everything (the first upload), as it would.
    final deskCloud = FakeCloud(serverNow: () => env.clock.now());
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: deskCloud,
      secrets: MemoryDeskSecretStore(),
      clock: env.clock,
    );
    addTearDown(engine.dispose);
    await engine.start();
    await engine.connect(
      owner: owner,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );

    // The phone reads what the desk pushed.
    final phoneCloud = FakeOwnerCloud.fromDesk(
      deskCloud,
      serverNow: () => env.clock.now(),
    );
    final phone = await OwnerTodayRepository(phoneCloud).load(now);

    final deskRepo = DashboardRepository(env.db);
    final from = monthStart(sameMomentLastMonth(now));
    final deskMoves = await deskRepo.moneyMoves(from);
    final deskStays = await deskRepo.stayNights(from);

    for (final p in MoneyPeriod.values) {
      final d = periodMoney(deskMoves, p, now);
      final m = periodMoney(phone.moves, p, now);
      expect(
        (m.received, m.refundsPaid, m.voided, m.net, m.before),
        (d.received, d.refundsPaid, d.voided, d.net, d.before),
        reason: '$p',
      );
      expect(
        (m.takings.cash, m.takings.mpesa),
        (d.takings.cash, d.takings.mpesa),
      );
      final dates = periodDates(p, now);
      List<(String, int, int)> rows(Iterable<StayNights> s) => [
        for (final r in nightsLetByCategory(
          s,
          first: dates.first,
          last: dates.last,
        ))
          (r.name, r.nights, r.value),
      ];
      expect(rows(phone.stays), rows(deskStays), reason: '$p');
    }
    List<(DateTime, int)> days(List<DayNet> l) => [
      for (final d in l) (d.day, d.net),
    ];
    expect(days(dailyNet(phone.moves, now)), days(dailyNet(deskMoves, now)));

    // The figures themselves, by hand: October so far is B's 1,800 + D's
    // 700 − the 1,200 refund (C's 2 Comfort nights, 1,200, voided).
    final month = periodMoney(phone.moves, MoneyPeriod.month, now);
    expect(
      (month.received, month.refundsPaid, month.voided, month.net),
      (2500, 1200, 1200, 1300),
    );
    // Nights let in October: A's 1 and 2 Oct, D's 21 Oct (Deluxe); B's 15
    // Oct only (2 refunded); C voided; D's overstay night not charged.
    expect(
      [
        for (final r in nightsLetByCategory(
          phone.stays,
          first: DateTime.utc(2026, 10, 1),
          last: DateTime.utc(2026, 10, 23),
        ))
          (r.name, r.nights, r.value),
      ],
      [('Deluxe', 3, 2100), ('Comfort', 1, 600)],
    );

    final deskMonth = thisMonth(
      moves: deskMoves,
      stays: deskStays,
      activeBeds: 2,
      now: now,
    );
    final phoneMonth = thisMonth(
      moves: phone.moves,
      stays: phone.stays,
      activeBeds: 2,
      now: now,
    );
    expect(
      (phoneMonth.revenue, phoneMonth.occupancy, phoneMonth.occupancyLastMonth),
      (deskMonth.revenue, deskMonth.occupancy, deskMonth.occupancyLastMonth),
    );

    // Beds: the same statuses from the same stays and clock.
    final deskBoard = await BedBoardRepository(env.db).watchBoard().first;
    Map<BoardStatus, int> counts(List<BoardRoom> rooms) => boardView(
      rooms,
      const BoardFilter(),
      now: now,
      graceMinutes: phone.graceMinutes,
    ).counts;
    expect(counts(phone.rooms), counts(deskBoard));
    expect(counts(phone.rooms)[BoardStatus.overstay], 1);
  });

  test('Drawer should hold: the phone, the desk’s Today card and the desk’s '
      'own expected cash agree (v2 PR 9a)', () async {
    final a = room.beds.first.id; // Deluxe 700
    final b = room.beds.last.id; // Comfort 600
    final shifts = ShiftRepository(env.db, env.audit);
    // The starting cash, then the desk's shift: 700 in, closed exact.
    await env.startDrawer(counted: 2000);
    await env.checkIn(a, by: desk);
    await env.closeShiftWith(
      desk,
      (await shifts.openShiftOnThisDevice())!.id,
      firstCount: 2700,
    );
    final closedAt = env.clock.now();
    // A new shift: 600 in, and a 700 entered by mistake, voided.
    env.clock.set(nairobiInstant(2026, 9, 30, 9));
    await env.checkIn(b, by: desk);
    env.clock.set(nairobiInstant(2026, 9, 30, 11));
    final stayA = (await (env.db.select(
      env.db.stays,
    )..where((s) => s.bedId.equals(a))).getSingle()).id;
    await env.checkOut(stayA, by: desk);
    await clean(a);
    final mistake = await env.checkIn(a, by: desk);
    await voidRow('payment', await paymentOf(mistake));
    final now = nairobiInstant(2026, 9, 30, 12);
    env.clock.set(now);

    final deskCloud = FakeCloud(serverNow: () => env.clock.now());
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: deskCloud,
      secrets: MemoryDeskSecretStore(),
      clock: env.clock,
    );
    addTearDown(engine.dispose);
    await engine.start();
    await engine.connect(
      owner: owner,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final phone = await OwnerTodayRepository(
      FakeOwnerCloud.fromDesk(deskCloud, serverNow: () => env.clock.now()),
    ).load(now);

    final deskHold = (await shifts.drawerHoldNow(owner))!;
    expect(await shifts.expectedNow(), 3300);
    expect(deskHold.amount, 3300);
    expect(phone.drawer!.amount, 3300);
    expect(phone.drawer!.lastCount.at, closedAt);
    expect(deskHold.lastCount.at, closedAt);
    expect(
      lastCountLine(phone.drawer!, now: now),
      lastCountLine(deskHold, now: now),
    );
    expect(lastCountLine(deskHold, now: now), 'Last count Tue 19:00 · Desk');
  });

  test('Cash: the phone’s To review, Drawer should hold, On shift and '
      'History equal the desk’s, row for row (v2 PR 9c)', () async {
    final a = room.beds.first.id; // Deluxe 700
    final b = room.beds.last.id; // Comfort 600
    final shifts = ShiftRepository(env.db, env.audit);
    // The starting cash, co-signed by the desk (named in its audit entry).
    await env.startDrawer(counted: 2000);
    // The desk's shift: 700 in, closed short twice, with a reason.
    await env.checkIn(a, by: desk);
    env.clock.set(nairobiInstant(2026, 9, 29, 22));
    await env.closeShiftWith(
      desk,
      (await shifts.openShiftOnThisDevice())!.id,
      firstCount: 2600,
      counted: 2650,
      reason: 'Gave change from my pocket',
    );
    // The supervisor checks the drawer: short, recounted, a reason.
    env.clock.set(nairobiInstant(2026, 9, 30, 8));
    final drawer = DrawerRepository(env.db, env.audit, env.hasher, env.clock);
    await drawer.recordCount(
      supervisor,
      await drawer.cosign(
        supervisor,
        presentUserId: desk.id,
        password: 'desk-pass',
      ),
      kind: DrawerCountKind.check,
      firstCount: 2600,
      recount: 2600,
      note: 'Counted with the desk',
    );
    // A new shift: 600 in, and a 700 entered by mistake, voided.
    env.clock.set(nairobiInstant(2026, 9, 30, 9));
    await env.checkIn(b, by: desk);
    env.clock.set(nairobiInstant(2026, 9, 30, 11));
    final stayA = (await (env.db.select(
      env.db.stays,
    )..where((s) => s.bedId.equals(a))).getSingle()).id;
    await env.checkOut(stayA, by: desk);
    await clean(a);
    final mistake = await env.checkIn(a, by: desk);
    await voidRow('payment', await paymentOf(mistake));
    final now = nairobiInstant(2026, 9, 30, 12);
    env.clock.set(now);

    final deskCloud = FakeCloud(serverNow: () => env.clock.now());
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: deskCloud,
      secrets: MemoryDeskSecretStore(),
      clock: env.clock,
    );
    addTearDown(engine.dispose);
    await engine.start();
    await engine.connect(
      owner: owner,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final phone = await OwnerCashRepository(
      FakeOwnerCloud.fromDesk(deskCloud, serverNow: () => env.clock.now()),
    ).load(owner, now);

    final reviews = CashReviewsRepository(env.db, env.audit);
    final deskPage = cashPageOf(
      chain: await shifts.drawerChain(owner),
      decisions: await reviews.decisions(),
      targets: await reviews.reviewTargets(),
      by: owner,
    );
    List<Object?> rows(CashPageData p) => [
      for (final e in p.chain)
        if (historyRowOf(e, decision: p.decisionOf(e)) case final r)
          (
            r.key,
            r.kind,
            r.title,
            r.meta,
            r.result,
            r.tone,
            r.isBreak,
            r.needsReview,
            r.matchedOnRecount,
            r.decision,
            '${r.detail}',
          ),
    ];
    expect(rows(phone.page), rows(deskPage));
    expect(phone.page.chain, hasLength(5));
    List<Object?> cards(CashPageData p) => [
      for (final r in p.reviews)
        (
          r.item.key,
          r.item.head,
          r.item.when,
          '${r.item.figures}',
          r.item.gapLine,
          r.item.voidedLine,
          r.item.note,
          r.item.closedBy,
          r.blocker,
        ),
    ];
    expect(cards(phone.page), cards(deskPage));
    expect(phone.page.reviews, hasLength(2));
    // The starting cash names who co-signed it, on both.
    final start = phone.page.chain.last;
    expect(historyRowOf(start).detail, contains(('Present', desk.fullName)));

    expect(phone.hold!.amount, await shifts.expectedNow());
    expect(phone.hold!.amount, 2600 + 600);
    expect(lastCheckLine(phone.page.chain), lastCheckLine(deskPage.chain));
    final deskOn = (await shifts.onShift(owner))!;
    final on = phone.onShift!;
    expect(
      (on.userName, on.openedAt, on.float, on.cashTaken, on.mpesa),
      (
        deskOn.shift.userName,
        deskOn.shift.openedAt,
        deskOn.shift.openingFloat,
        deskOn.cashTaken,
        deskOn.mpesa,
      ),
    );
    expect((on.cashTaken, on.mpesa), (600, 0));
  });

  test('Reports, Cash & staff and Occupancy & beds: the phone’s equal the '
      'desk’s, and each shift equals Cash’s row (v2 PR 10b)', () async {
    final a = room.beds.first.id; // Deluxe 700
    final b = room.beds.last.id; // Comfort 600
    final shifts = ShiftRepository(env.db, env.audit);
    final drawer = DrawerRepository(env.db, env.audit, env.hasher, env.clock);
    await env.startDrawer(counted: 2000);
    // The desk's shift: 700 in, closed short 50 with a reason; the
    // supervisor approves it.
    await env.checkIn(a, by: desk);
    env.clock.set(nairobiInstant(2026, 9, 29, 22));
    final first = (await shifts.openShiftOnThisDevice())!.id;
    await env.closeShiftWith(
      desk,
      first,
      firstCount: 2600,
      counted: 2650,
      reason: 'Gave change from my pocket',
    );
    env.clock.set(nairobiInstant(2026, 9, 29, 22, 30));
    await CashReviewsRepository(
      env.db,
      env.audit,
    ).decide(supervisor, ReviewTargetKind.shift, first, approve: true);
    // A check that misses (waiting), then a collection that matches.
    env.clock.set(nairobiInstant(2026, 9, 30, 8));
    Future<CosignToken> cosign() => drawer.cosign(
      supervisor,
      presentUserId: desk.id,
      password: 'desk-pass',
    );
    await drawer.recordCount(
      supervisor,
      await cosign(),
      kind: DrawerCountKind.check,
      firstCount: 2600,
      recount: 2600,
      note: 'Counted with the desk',
    );
    env.clock.set(nairobiInstant(2026, 9, 30, 8, 30));
    await drawer.recordCount(
      supervisor,
      await cosign(),
      kind: DrawerCountKind.collect,
      firstCount: 2600,
      removed: 2000,
    );
    // A new shift: B for one night; A for three nights, out early (a
    // refund request for two); a check-in entered by mistake, voided.
    env.clock.set(nairobiInstant(2026, 9, 30, 9));
    await env.checkIn(b, by: desk);
    env.clock.set(nairobiInstant(2026, 9, 30, 11));
    final stayA = (await (env.db.select(
      env.db.stays,
    )..where((s) => s.bedId.equals(a))).getSingle()).id;
    await env.checkOut(stayA, by: desk);
    await clean(a);
    final threeNights = await env.checkIn(a, by: desk, nights: 3);
    env.clock.set(nairobiInstant(2026, 9, 30, 11, 30));
    await env.checkOut(threeNights, by: desk);
    await clean(a);
    final mistake = await env.checkIn(a, by: desk);
    await voidRow('payment', await paymentOf(mistake));
    final now = nairobiInstant(2026, 9, 30, 12);
    env.clock.set(now);

    final deskCloud = FakeCloud(serverNow: () => env.clock.now());
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: deskCloud,
      secrets: MemoryDeskSecretStore(),
      clock: env.clock,
    );
    addTearDown(engine.dispose);
    await engine.start();
    await engine.connect(
      owner: owner,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final phoneCloud = FakeOwnerCloud.fromDesk(
      deskCloud,
      serverNow: () => env.clock.now(),
    );
    final reports = OwnerReportsRepository(
      phoneCloud,
      OwnerCashRepository(phoneCloud),
    );
    const sep = ReportMonth(2026, 9);

    final phone = cashAndStaff(
      await reports.staff(owner, sep, now),
      sep,
      now: now,
    );
    final deskStaff = cashAndStaff(
      await deskStaffRows(env.db, env.audit, owner),
      sep,
      now: now,
    );
    expect(staffAll(phone), staffAll(deskStaff));

    // The receptionist who worked the shifts, then the owner, who has no
    // shift but made a void this month: "No shifts", listed all the same.
    expect([for (final p in phone.people) p.id], [desk.id, owner.id]);
    expect(phone.people.last.summaryLine, 'No shifts · 1 void');
    expect(phone.people.last.voids, 1);
    final person = phone.people.first;
    expect(
      (
        person.shifts.length,
        person.approved,
        person.waiting,
        person.short,
        person.refundsRequested,
        person.refundsRequestedAmount,
      ),
      (2, 1, 0, 50, 1, 1400),
    );
    expect(person.shifts.first.resultLine, 'Short KES 50 · approved');
    expect(person.shifts.last.resultLine, 'Still open');
    // Each closed shift's figures are Cash's row for it.
    final cash = (await OwnerCashRepository(phoneCloud).load(owner, now)).page;
    for (final s in person.shifts) {
      final close = cash.chain
          .whereType<ShiftClosedEntry>()
          .where((e) => e.shiftId == s.shiftId)
          .firstOrNull;
      expect((s.expected, s.counted), (close?.expected, close?.counted));
      if (close != null) {
        expect(cash.decisionOf(close)?.decision, ReviewDecision.approved);
      }
    }
    expect((phone.drawer.checks, phone.drawer.checksMatched), (1, 0));
    expect(phone.drawer.collections, [
      (at: nairobiInstant(2026, 9, 30, 8, 30), taken: 2000, left: 600),
    ]);
    expect(phone.drawer.start?.counted, 2000);

    expect(
      occupancyAll(
        occupancyAndBeds(await reports.load(sep, now), sep, now: now),
      ),
      occupancyAll(
        occupancyAndBeds(await deskReportRows(env.db), sep, now: now),
      ),
    );
  });

  test('Reports, the Monthly summary: the phone’s equals the desk’s for '
      'each month, and Money’s and Today’s figures (v2 PR 10a)', () async {
    final a = room.beds.first.id; // Deluxe 700
    final b = room.beds.last.id; // Comfort 600
    DateTime at(int m, int d, [int h = 0, int min = 0]) =>
        nairobiInstant(2026, m, d, h, min);

    // 20 Nov: the whole room, one payment, 2 nights (to 22 Nov 10:00).
    env.clock.set(at(11, 20, 19));
    final [roomA, roomB] = await env.checkInBeds([a, b], by: desk, nights: 2);
    // 22 Nov 09:00: A extended a night (no overstay); B leaves at 10:30,
    // within the grace period.
    env.clock.set(at(11, 22, 9));
    await env.extend(roomA, by: desk);
    env.clock.set(at(11, 22, 10, 30));
    await env.checkOut(roomB, by: desk);
    // 23 Nov 15:00: A leaves late (paid to 10:00): a late checkout, an
    // overstay from 11:00 to 15:00.
    env.clock.set(at(11, 23, 15));
    await env.checkOut(roomA, by: desk);
    // 29 Nov: A for a night (to 30 Nov 10:00); out 1 Dec 12:00, late: an
    // overstay across the month end.
    env.clock.set(at(11, 29, 19));
    await clean(a);
    final a2 = await env.checkIn(a, by: desk);
    // 30 Nov: B for 3 nights; out 1 Dec 10:30: 2 nights refunded, paid
    // out on 2 Dec.
    env.clock.set(at(11, 30, 20));
    await clean(b);
    final b2 = await env.checkIn(b, by: desk, nights: 3);
    env.clock.set(at(12, 1, 10, 30));
    await env.checkOut(b2, by: desk);
    env.clock.set(at(12, 1, 12));
    await env.checkOut(a2, by: desk);
    final refund = await env.db.select(env.db.refunds).getSingle();
    await write(
      'refund.approve',
      (w) => w.insert(
        env.db.refundDecisions,
        RefundDecisionsCompanion.insert(
          refundId: refund.id,
          decision: 'approved',
          decidedBy: owner.id,
          decidedAt: env.clock.now(),
        ),
      ),
    );
    env.clock.set(at(12, 2, 12));
    final shift = await ShiftRepository(
      env.db,
      env.audit,
    ).openShiftOnThisDevice();
    await env.audit.writeWithAudit(
      action: 'refund.pay',
      userId: desk.id,
      body: (w) => w.update(
        env.db.refunds,
        refund.id,
        RefundsCompanion(
          method: const Value('cash'),
          shiftId: Value(shift!.id),
          paidBy: Value(desk.id),
          paidAt: Value(env.clock.now()),
          receiptNumber: const Value('R-000099'),
        ),
      ),
    );
    // 2 Dec: the 22 Nov extension's payment voided (November's money).
    final extension = await (env.db.select(
      env.db.stayCharges,
    )..where((c) => c.kind.equals('extension'))).getSingle();
    await voidRow('payment', extension.paymentId);
    // 3 Dec: A for a night; still in the bed now, overstaying.
    env.clock.set(at(12, 3, 19));
    await clean(a);
    await env.checkIn(a, by: desk);
    final now = at(12, 5, 9, 30);
    env.clock.set(now);

    final deskCloud = FakeCloud(serverNow: () => env.clock.now());
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: deskCloud,
      secrets: MemoryDeskSecretStore(),
      clock: env.clock,
    );
    addTearDown(engine.dispose);
    await engine.start();
    await engine.connect(
      owner: owner,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final phoneCloud = FakeOwnerCloud.fromDesk(
      deskCloud,
      serverNow: () => env.clock.now(),
    );
    final reports = OwnerReportsRepository(
      phoneCloud,
      OwnerCashRepository(phoneCloud),
    );
    final deskRows = await deskReportRows(env.db);

    String all(MonthlySummary s) => [
      s.net,
      s.netBefore,
      s.netLine,
      s.money.received,
      s.money.refundsPaid,
      s.money.voided,
      s.money.takings.cash,
      s.money.takings.mpesa,
      s.cashPercent,
      s.bedNightsLet,
      s.bedNightsAvailable,
      s.occupancy,
      s.occupancyBefore,
      s.occupancyLine,
      [
        for (final c in s.categories)
          (c.name, c.nights, c.value, c.averagePrice),
      ],
      (
        s.counts.checkIns,
        s.counts.bedsLet,
        s.counts.extensions,
        s.counts.refunds,
        s.counts.refundsAmount,
        s.counts.voids,
        s.counts.voidsAmount,
        s.counts.overstays,
      ),
    ].join(' | ');

    expect(
      reportMonths(firstData: await reports.firstPaymentAt(), now: now),
      const [ReportMonth(2026, 12), ReportMonth(2026, 11)],
    );
    for (final month in [
      const ReportMonth(2026, 10),
      const ReportMonth(2026, 11),
      const ReportMonth(2026, 12),
    ]) {
      final phone = monthlySummary(
        await reports.load(month, now),
        month,
        now: now,
      );
      final desk = monthlySummary(deskRows, month, now: now);
      expect(all(phone), all(desk), reason: '$month');
      expect(
        occupancyAll(
          occupancyAndBeds(await reports.load(month, now), month, now: now),
        ),
        occupancyAll(occupancyAndBeds(deskRows, month, now: now)),
        reason: '$month',
      );
    }

    final nov = monthlySummary(
      await reports.load(const ReportMonth(2026, 11), now),
      const ReportMonth(2026, 11),
      now: now,
    );
    // The room (one event, two beds), A on the 29th, B on the 30th; A's
    // extension; A's late checkout and the overstay into December; the
    // extension's 700, voided in December, counted by its own date.
    expect(
      (
        nov.counts.checkIns,
        nov.counts.bedsLet,
        nov.counts.extensions,
        nov.counts.overstays,
        nov.counts.voids,
        nov.counts.voidsAmount,
      ),
      (3, 4, 1, 2, 1, 700),
    );
    final dec = monthlySummary(
      await reports.load(ReportMonth.of(now), now),
      ReportMonth.of(now),
      now: now,
    );
    // A's late checkout on the 1st (2 nights) and the 3rd's check-in in;
    // B's 1,200 refund out.
    expect(
      (
        dec.counts.checkIns,
        dec.counts.overstays,
        dec.counts.refunds,
        dec.counts.refundsAmount,
        dec.counts.voids,
      ),
      (1, 2, 1, 1200, 0),
    );

    // The same figures as Money and Today show this month.
    final today = await OwnerTodayRepository(phoneCloud).load(now);
    final money = periodMoney(today.moves, MoneyPeriod.month, now);
    expect(
      (
        dec.net,
        dec.money.received,
        dec.money.refundsPaid,
        dec.money.voided,
        dec.netBefore,
        dec.money.takings.cash,
        dec.money.takings.mpesa,
      ),
      (
        money.net,
        money.received,
        money.refundsPaid,
        money.voided,
        money.before,
        money.takings.cash,
        money.takings.mpesa,
      ),
    );
    final beds = BedsNow.fromCounts(
      boardView(
        today.rooms,
        const BoardFilter(),
        now: now,
        graceMinutes: today.graceMinutes,
      ).counts,
    );
    final month = thisMonth(
      moves: today.moves,
      stays: today.stays,
      activeBeds: beds.total,
      now: now,
    );
    expect(
      (dec.net, dec.netBefore, dec.occupancy, dec.occupancyBefore),
      (
        month.revenue,
        month.revenueLastMonth,
        month.occupancy,
        month.occupancyLastMonth,
      ),
    );
    final dates = periodDates(MoneyPeriod.month, now);
    expect(
      [for (final c in dec.categories) (c.name, c.nights, c.value)],
      [
        for (final c in nightsLetByCategory(
          today.stays,
          first: dates.first,
          last: dates.last,
        ))
          (c.name, c.nights, c.value),
      ],
    );
  });
}
