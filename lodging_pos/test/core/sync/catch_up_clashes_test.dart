import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/app_version.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/database_files_native.dart';
import 'package:lodging_pos/core/database/mark_keeper.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/settings/settings_repository.dart';
import 'package:lodging_pos/core/sync/desk_secret_store.dart';
import 'package:lodging_pos/core/sync/restored_rows.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/core/sync/sync_store.dart';
import 'package:lodging_pos/features/backup/data/backup_service.dart';
import 'package:lodging_pos/features/receipts/data/receipts_repository.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixtures.dart';

/// Catching up when work not sent from here clashes with the cloud
/// (story/desk-db-guards-4). The real 24 Nov shape: every shift was closed
/// when the 11:03 backup was made; after it, the desk opened a shift and let
/// B1 (R-000002), all sent. The backup was put back, and on 24 Nov, offline,
/// the desk opened another shift and let B1 again, with its own R-000002.
/// Online, the cloud proves the file behind and the owner catches up: each
/// clash is sorted out, listed for the owner, and sync carries on.
void main() {
  late Directory root;
  late String data;
  late String second;
  late FakeCloud cloud;
  late MemoryDeskSecretStore secrets;
  late String a1Room;
  late String b1Bed;
  late String lostShift;
  late String lostStay;

  String live() => '$data${Platform.pathSeparator}$databaseFileName';
  String markIn(String folder) =>
      '$folder${Platform.pathSeparator}$markFileName';
  DeskStamp build() => AppBuild.current.stamp;

  Future<(TestEnv, SyncEngine)> open(DateTime at) async {
    final env = TestEnv(executor: NativeDatabase(File(live())));
    env.clock.set(at);
    env.owner = (await env.users.findByUsername(testOwner.username))?.account;
    env.audit.onCommitted = MarkKeeper(
      env.db,
      MarkFiles(data, second, build: build()),
      env.clock,
    ).afterCommit;
    final engine = SyncEngine(
      db: env.db,
      audit: env.audit,
      cloud: cloud,
      secrets: secrets,
      clock: env.clock,
    );
    cloud.serverNow = () => env.clock.now();
    await engine.start();
    return (env, engine);
  }

  Future<void> close(TestEnv env, SyncEngine engine) async {
    await engine.dispose();
    await env.close();
  }

  Future<UserAccount> supervisorOf(TestEnv env) async =>
      (await env.users.findByUsername('supervisor'))!.account;

  /// The work done on the old copy before anyone knew: offline, so nothing
  /// was sent; the cloud then proves the file behind.
  Future<(TestEnv, SyncEngine)> workedOffline(
    DateTime at,
    Future<void> Function(TestEnv env) work,
  ) async {
    File(markIn(data)).deleteSync();
    File(markIn(second)).deleteSync();
    cloud.offline = true;
    final (env, engine) = await open(at);
    await work(env);
    expect(await SyncStore(env.db).pendingCount(), isNonZero);
    cloud.offline = false;
    expect(await engine.checkCloud(), isNotNull);
    expect(engine.status.phase, SyncPhase.behind);
    return (env, engine);
  }

  Future<CatchUpReport> catchUp(TestEnv env, SyncEngine engine) =>
      engine.catchUp(
        by: env.owner!,
        password: testOwner.password,
        code: cloud.newCatchUpCode(),
      );

  Future<ShiftRow> shiftRow(TestEnv env, String id) =>
      (env.db.select(env.db.shifts)..where((s) => s.id.equals(id))).getSingle();

  Future<StayRow> stayRow(TestEnv env, String id) =>
      (env.db.select(env.db.stays)..where((s) => s.id.equals(id))).getSingle();

  setUp(() async {
    root = Directory.systemTemp.createTempSync('catch_up_clashes');
    data = '${root.path}${Platform.pathSeparator}data';
    Directory(data).createSync(recursive: true);
    second = '${root.path}${Platform.pathSeparator}local';
    cloud = FakeCloud();
    secrets = MemoryDeskSecretStore();

    // Wed 11 Nov: connected; A1 let in the first shift, which closes on a
    // matching count before the backup; B1 is ready.
    final first = TestEnv(executor: NativeDatabase(File(live())));
    first.clock.set(nairobiInstant(2026, 11, 11, 10));
    await first.createFirstSupervisor(testSetup);
    await first.close();
    var (env, engine) = await open(nairobiInstant(2026, 11, 11, 10, 30));
    await engine.connect(
      owner: (await env.users.findByUsername(testOwner.username))!.account,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final supervisor = await supervisorOf(env);
    final rooms = RoomsRepository(env.db, env.audit);
    Future<RoomSummary> newRoom(String number) => rooms.createRoom(
      supervisor,
      NewRoom(
        number: number,
        floor: null,
        notes: null,
        bedACategoryId: SeedIds.deluxe,
        bedBCategoryId: null,
      ),
    );
    final a1 = await newRoom('A1');
    a1Room = a1.id;
    b1Bed = (await newRoom('B1')).beds.single.id;
    await env.checkIn(a1.beds.single.id, by: supervisor);
    final shifts = ShiftRepository(env.db, env.audit);
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 2));
    await env.closeShiftWith(
      supervisor,
      (await shifts.openShiftOnThisDevice())!.id,
      firstCount: 700,
    );
    await engine.syncNow();

    // 11:03: the backup.
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 3));
    final backups = '$data${Platform.pathSeparator}backups';
    final backupName = (await BackupService(
      env.db,
      env.audit,
      env.clock,
      SettingsRepository(env.db),
      folder: backups,
      marks: MarkFiles(data, second, build: build()),
    ).backUp(reason: BackupReason.daily)).file.name;

    // 11:06, all sent: a new shift lets B1 (R-000002).
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 6));
    lostStay = await env.checkIn(b1Bed, by: supervisor);
    lostShift = (await shifts.openShiftOnThisDevice())!.id;
    await engine.syncNow();
    expect(await SyncStore(env.db).unsent(limit: 10), isEmpty);
    await close(env, engine);

    // The live file replaced by the 11:03 backup.
    for (final side in ['-wal', '-shm']) {
      final f = File('${live()}$side');
      if (f.existsSync()) f.deleteSync();
    }
    File('$backups${Platform.pathSeparator}$backupName').copySync(live());
  });
  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // A failed test left a file open; the temp folder is left behind.
    }
  });

  test('the 24 Nov case with work since: the cloud’s older shift comes back '
      'open after the restore, this PC’s receipt gets the next free number, '
      'B1 stays with the later guest and is flagged; each is listed for the '
      'owner and audited; sync carries on with no refusal and no receipt '
      'number twice', () async {
    late String hereStay;
    late String hereShift;
    final (env, engine) = await workedOffline(
      nairobiInstant(2026, 11, 24, 9, 40),
      (env) async {
        hereStay = await env.checkIn(b1Bed, by: await supervisorOf(env));
        hereShift = (await ShiftRepository(
          env.db,
          env.audit,
        ).openShiftOnThisDevice())!.id;
      },
    );
    final hereReceipt = (await env.db.select(env.db.payments).get())
        .singleWhere((p) => p.receiptNumber == 'R-000002');

    final report = await catchUp(env, engine);

    // Two open shifts: the cloud's (older) is open after the restore; the
    // one taking money is this PC's.
    final lost = await shiftRow(env, lostShift);
    expect((lost.status, lost.afterRestore), ('open', true));
    final mine = await shiftRow(env, hereShift);
    expect((mine.status, mine.afterRestore), ('open', false));
    final shifts = ShiftRepository(env.db, env.audit);
    expect((await shifts.openShiftOnThisDevice())!.id, hereShift);

    // The receipt: this PC's R-000002 is now R-000003, printed as R-000002;
    // the cloud's R-000002 is here as it was.
    final payments = {
      for (final p in await env.db.select(env.db.payments).get()) p.id: p,
    };
    expect(
      (
        payments[hereReceipt.id]!.receiptNumber,
        payments[hereReceipt.id]!.firstReceiptNumber,
      ),
      ('R-000003', 'R-000002'),
    );
    expect([for (final p in payments.values) p.receiptNumber]..sort(), [
      'R-000001',
      'R-000002',
      'R-000003',
    ]);
    // Its reprint says what it was first printed as.
    final reprint = await ReceiptsRepository(
      env.db,
      env.audit,
    ).receipt(hereReceipt.id);
    expect(reprint.receiptNumber, 'R-000003');
    expect(reprint.firstPrinted, 'First printed as R-000002');
    expect(report.counterAfter, 4);
    expect(
      (await env.db.select(env.db.receiptCounter).getSingle()).nextNumber,
      4,
    );

    // B1: the later check-in (this PC's, 24 Nov) keeps the bed; the cloud's
    // stay is closed when it began, by the owner; the bed is flagged.
    final kept = await stayRow(env, hereStay);
    final closed = await stayRow(env, lostStay);
    expect(kept.status, 'active');
    expect(closed.status, 'closed');
    expect(closed.checkedOutAt, kept.checkInAt);
    expect(closed.checkedOutBy, env.owner!.id);
    final bed = await (env.db.select(
      env.db.beds,
    )..where((b) => b.id.equals(b1Bed))).getSingle();
    expect(bed.restoreWarning, contains('B1'));

    // Listed for the owner, and audited, one entry each.
    expect(report.fixes, hasLength(3));
    expect(report.fixes.join('\n'), contains('R-000002'));
    expect(report.fixes.join('\n'), contains('R-000003'));
    expect(report.fixes.join('\n'), contains('B1'));
    for (final action in [
      'restore.receipt_renumbered',
      'restore.shift_after_restore',
      'restore.bed_let_twice',
    ]) {
      final entries = await env.auditFor(action);
      expect(entries, hasLength(1), reason: action);
      expect(entries.single.userId, env.owner!.id, reason: action);
    }
    expect(await env.auditFor('desk.restore_caught_up'), hasLength(1));

    // Sync carries on: everything goes up, the cloud agrees.
    await engine.syncNow();
    expect(engine.status.phase, SyncPhase.online);
    expect(engine.status.problem, isNull);
    expect(await SyncStore(env.db).unsent(limit: 10), isEmpty);
    final c = cloud.tables;
    expect(c['shifts']![lostShift]!['after_restore'], isTrue);
    expect(c['shifts']![hereShift]!['status'], 'open');
    expect(c['stays']![lostStay]!['status'], 'closed');
    expect(c['stays']![hereStay]!['status'], 'active');
    expect(c['beds']![b1Bed]!['restore_warning'], contains('B1'));
    expect(c['payments']![hereReceipt.id]!['receipt_number'], 'R-000003');
    expect(c['payments']![hereReceipt.id]!['first_receipt_number'], 'R-000002');
    final numbers = [
      for (final p in c['payments']!.values) p['receipt_number'],
    ];
    expect(numbers.toSet(), hasLength(numbers.length));
    expect(await engine.checkCloud(), isNull);

    // The shift open after the restore: the supervisor closes it with the
    // blind count; it always goes to review, stays marked, and never moves
    // the drawer (its float, 700, plus B1's 700 in it).
    final supervisor = await supervisorOf(env);
    final hold = (await shifts.drawerHoldNow(env.owner!))!.amount;
    expect(
      await shifts.submitCount(supervisor, lostShift, 1400),
      isA<CountClosed>(),
    );
    final done = await shiftRow(env, lostShift);
    expect(
      (done.status, done.afterRestore, done.needsReview),
      ('closed', true, true),
    );
    expect((await shifts.drawerHoldNow(env.owner!))!.amount, hold);
    expect((await shifts.openShiftOnThisDevice())!.id, hereShift);
    await engine.syncNow();
    expect(engine.status.problem, isNull);
    expect(cloud.tables['shifts']![lostShift]!['status'], 'closed');
    await close(env, engine);
  });

  test(
    'the other way round: this PC’s shift and check-in are the older '
    '(a clock behind): this PC’s shift is the one open after the restore, '
    'the cloud’s guest keeps B1, and this PC’s stay goes up closed',
    () async {
      late String hereStay;
      late String hereShift;
      final (env, engine) = await workedOffline(
        nairobiInstant(2026, 11, 11, 11, 4),
        (env) async {
          hereStay = await env.checkIn(b1Bed, by: await supervisorOf(env));
          hereShift = (await ShiftRepository(
            env.db,
            env.audit,
          ).openShiftOnThisDevice())!.id;
        },
      );
      env.clock.set(nairobiInstant(2026, 11, 24, 9, 50));

      final report = await catchUp(env, engine);

      expect((await shiftRow(env, hereShift)).afterRestore, isTrue);
      expect((await shiftRow(env, lostShift)).afterRestore, isFalse);
      expect(
        (await ShiftRepository(env.db, env.audit).openShiftOnThisDevice())!.id,
        lostShift,
      );
      final here = await stayRow(env, hereStay);
      expect(here.status, 'closed');
      expect(here.checkedOutAt, (await stayRow(env, lostStay)).checkInAt);
      expect((await stayRow(env, lostStay)).status, 'active');
      expect(report.fixes, hasLength(3));

      await engine.syncNow();
      expect(engine.status.problem, isNull);
      expect(cloud.tables['stays']![hereStay]!['status'], 'closed');
      expect(cloud.tables['shifts']![hereShift]!['after_restore'], isTrue);
      await close(env, engine);
    },
  );

  group('a record changed both here and in the cloud: the later change '
      'wins, listed for the owner', () {
    Future<(TestEnv, SyncEngine)> roomNotes({required DateTime cloudAt}) async {
      final (env, engine) = await workedOffline(
        nairobiInstant(2026, 11, 24, 9, 40),
        (env) async {
          final r = await RoomsRepository(env.db, env.audit).room(a1Room);
          await RoomsRepository(env.db, env.audit).updateRoom(
            await supervisorOf(env),
            a1Room,
            RoomEdit(number: r.number, floor: null, notes: 'Here'),
          );
        },
      );
      final row = cloud.tables['rooms']![a1Room]!;
      row['notes'] = 'Cloud';
      row['updated_at'] = cloudAt.toIso8601String();
      return (env, engine);
    }

    Future<String?> notesHere(TestEnv env) async => (await (env.db.select(
      env.db.rooms,
    )..where((r) => r.id.equals(a1Room))).getSingle()).notes;

    test('this PC’s, made later: kept, and it goes up', () async {
      final (env, engine) = await roomNotes(
        cloudAt: nairobiInstant(2026, 11, 11, 11, 10),
      );
      final report = await catchUp(env, engine);
      expect(await notesHere(env), 'Here');
      expect(report.fixes.single, contains('this PC'));
      expect(await env.auditFor('restore.changed_both'), hasLength(1));
      await engine.syncNow();
      expect(engine.status.problem, isNull);
      expect(cloud.tables['rooms']![a1Room]!['notes'], 'Here');
      await close(env, engine);
    });

    test('the cloud’s, made later: taken, and this PC’s isn’t sent over '
        'it', () async {
      final (env, engine) = await roomNotes(
        cloudAt: nairobiInstant(2026, 11, 24, 9, 45),
      );
      final report = await catchUp(env, engine);
      expect(await notesHere(env), 'Cloud');
      expect(report.fixes.single, contains('cloud'));
      await engine.syncNow();
      expect(engine.status.problem, isNull);
      expect(cloud.tables['rooms']![a1Room]!['notes'], 'Cloud');
      await close(env, engine);
    });
  });

  group('still refused, nothing written (the technician sorts it out):', () {
    test(
      'an M-Pesa code used here and in the cloud on different payments',
      () async {
        final (env, engine) = await workedOffline(
          nairobiInstant(2026, 11, 24, 9, 40),
          (env) async => env.checkIn(
            b1Bed,
            by: await supervisorOf(env),
            mpesaCode: 'QK12ABC345',
          ),
        );
        // The cloud's lost B1 payment had the same code.
        final lost = cloud.tables['payments']!.values.singleWhere(
          (p) => p['receipt_number'] == 'R-000002',
        );
        lost['method'] = 'paybill';
        lost['mpesa_code'] = 'QK12ABC345';
        final before = await env.db.select(env.db.payments).get();
        await expectLater(
          catchUp(env, engine),
          throwsA(
            isA<CatchUpClash>().having(
              (e) => e.clashes.single,
              'clash',
              contains('QK12ABC345'),
            ),
          ),
        );
        expect(await env.db.select(env.db.payments).get(), before);
        expect(engine.status.phase, SyncPhase.behind);
        await close(env, engine);
      },
    );

    test(
      'a shift closed both here and in the cloud, on different counts',
      () async {
        late String hereShift;
        final (env, engine) = await workedOffline(
          nairobiInstant(2026, 11, 24, 9, 40),
          (env) async {
            final supervisor = await supervisorOf(env);
            await env.checkIn(b1Bed, by: supervisor);
            hereShift = (await ShiftRepository(
              env.db,
              env.audit,
            ).openShiftOnThisDevice())!.id;
            await env.closeShiftWith(supervisor, hereShift, firstCount: 1400);
          },
        );
        // The same shift, closed in the cloud on another count.
        final mine = (await SyncStore(
          env.db,
        ).rowsAfter('shifts', null, limit: 100)).map((r) => r.row);
        final row = {...mine.singleWhere((s) => s['id'] == hereShift)};
        cloud.tables['shifts']![hereShift] = {
          ...row,
          'counted_cash': 1300,
          'first_count': 1300,
          'variance': -100,
          'updated_at': nairobiInstant(2026, 11, 24, 9, 41).toIso8601String(),
        };
        final before = await env.db.select(env.db.shifts).get();
        await expectLater(
          catchUp(env, engine),
          throwsA(
            isA<CatchUpClash>().having(
              (e) => e.clashes.join(),
              'clashes',
              contains('closed here and in the cloud'),
            ),
          ),
        );
        expect(await env.db.select(env.db.shifts).get(), before);
        expect(engine.status.phase, SyncPhase.behind);
        await close(env, engine);
      },
    );
  });
}
