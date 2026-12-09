import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/app_version.dart';
import 'package:lodging_pos/core/auth/permissions.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/database_files_native.dart';
import 'package:lodging_pos/core/database/desk_startup.dart';
import 'package:lodging_pos/core/database/mark_keeper.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/settings/settings_repository.dart';
import 'package:lodging_pos/core/sync/cloud.dart';
import 'package:lodging_pos/core/sync/desk_secret_store.dart';
import 'package:lodging_pos/core/sync/restored_rows.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/core/sync/sync_store.dart';
import 'package:lodging_pos/features/backup/data/backup_service.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/data/staff_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';

import '../../helpers/fake_cloud.dart';
import '../../helpers/fixtures.dart';

/// Catching up with the cloud (story/desk-db-guards-3): the 24 Nov case
/// with real files, as in restore_after_sync_test.dart, but with more
/// work after the 11:03 backup (a checkout, a shift closed, a new shift
/// and receipt). The live file goes back to the backup, the cloud proves
/// it behind, and the owner brings the records back with the technician's
/// one-time code.
void main() {
  late Directory root;
  late String data;
  late String second;
  late FakeCloud cloud;
  late MemoryDeskSecretStore secrets;
  late String a1Stay;
  late String a2Stay;
  late String firstShift;
  late String secondShift;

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

  Future<String> bed(TestEnv env, String number) async =>
      (await RoomsRepository(env.db, env.audit).createRoom(
        await supervisorOf(env),
        NewRoom(
          number: number,
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: null,
        ),
      )).beds.single.id;

  Future<DeskInspection> inspect() =>
      inspectDataFolder(data, secondFolder: second);

  /// Every row of [table] on the desk, as it goes up.
  Future<Map<String, Map<String, Object?>>> deskRows(
    TestEnv env,
    String table,
  ) async => {
    for (final r in await SyncStore(
      env.db,
    ).rowsAfter(table, null, limit: 100000))
      r.row[table == 'settings' ? 'key' : 'id']! as String: r.row,
  };

  /// Every row the cloud holds that a catch-up brings back, as it holds it.
  Map<String, List<Map<String, Object?>>> cloudRows(String deviceId) => {
    for (final t in [...SyncStore.deskTables, ...SyncStore.ownerTables])
      t: [
        for (final r
            in cloud.tables[t]?.values ?? const <Map<String, Object?>>[])
          if (t != 'audit_log' || r['device_id'] == deviceId)
            {
              for (final MapEntry(:key, :value) in r.entries)
                if (key != 'password_hash') key: value,
            },
      ],
  };

  Future<int> payments(TestEnv env) async =>
      (await env.db.select(env.db.payments).get()).length;

  /// The 24 Nov morning: both marks gone (the whole folder came back), the
  /// desk opened online, and the cloud proved it behind.
  Future<(TestEnv, SyncEngine)> behind() async {
    File(markIn(data)).deleteSync();
    File(markIn(second)).deleteSync();
    final (env, engine) = await open(nairobiInstant(2026, 11, 24, 9, 51));
    expect(await engine.checkCloud(), isNotNull);
    expect(engine.status.phase, SyncPhase.behind);
    return (env, engine);
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('catch_up');
    data = '${root.path}${Platform.pathSeparator}data';
    Directory(data).createSync(recursive: true);
    second = '${root.path}${Platform.pathSeparator}local';
    cloud = FakeCloud();
    secrets = MemoryDeskSecretStore();

    // Wed 11 Nov: connected, a guest in A1, everything sent.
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
    a1Stay = await env.checkIn(await bed(env, 'A1'), by: supervisor);
    final shifts = ShiftRepository(env.db, env.audit);
    firstShift = (await shifts.openShiftOnThisDevice())!.id;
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

    // After it, all sent: A1 checks out (11:04), the shift closes on a
    // matching count (11:05), a guest in A2 opens a new shift with a new
    // receipt (11:06).
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 4));
    await env.checkOut(a1Stay, by: supervisor);
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 5));
    await env.closeShiftWith(supervisor, firstShift, firstCount: 700);
    env.clock.set(nairobiInstant(2026, 11, 11, 11, 6));
    a2Stay = await env.checkIn(await bed(env, 'A2'), by: supervisor);
    secondShift = (await shifts.openShiftOnThisDevice())!.id;
    expect(secondShift, isNot(firstShift));
    await engine.syncNow();
    expect(await SyncStore(env.db).unsent(limit: 10), isEmpty);
    await close(env, engine);

    // 24 Nov: the live file replaced by the 11:03 backup.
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

  test('the owner brings the records back with the technician’s code: the '
      'file then holds what the cloud holds, beds, stays and drawer right; '
      'the counter goes above the cloud’s; behind is cleared, audited, the '
      'marks raised; sync carries on with no refusal', () async {
    final (env, engine) = await behind();
    final owner = env.owner!;
    final deviceId = await env.db.deviceId();

    final report = await engine.catchUp(
      by: owner,
      password: testOwner.password,
      code: cloud.newCatchUpCode(),
    );

    // Everything the cloud holds is here, as the cloud holds it.
    for (final MapEntry(key: table, value: rows) in cloudRows(
      deviceId,
    ).entries) {
      final here = await deskRows(env, table);
      for (final row in rows) {
        final key = row[table == 'settings' ? 'key' : 'id']! as String;
        final mine = here[key];
        expect(mine, isNotNull, reason: '$table $key');
        expect(
          {for (final k in mine!.keys) k: row[k]},
          mine,
          reason: '$table $key',
        );
      }
    }
    expect(report.added['payments'], 1);
    expect(report.added['shifts'], 1);
    expect(report.updated['stays'], 1, reason: 'A1 checked out');
    expect(report.updated['shifts'], 1, reason: 'the first shift closed');

    // The beds, stays and drawer, as the desk shows them.
    final stays = {
      for (final s in await env.db.select(env.db.stays).get()) s.id: s,
    };
    expect(stays[a1Stay]!.status, 'closed');
    expect(stays[a2Stay]!.status, 'active');
    final a1Bed = await (env.db.select(
      env.db.beds,
    )..where((b) => b.id.equals(stays[a1Stay]!.bedId))).getSingle();
    expect(a1Bed.cleanliness, 'not_cleaned');
    final shifts = ShiftRepository(env.db, env.audit);
    expect((await shifts.openShiftOnThisDevice())!.id, secondShift);
    expect(
      (await shifts.drawerHoldNow(owner))!.amount,
      1400,
      reason: '700 counted at 11:05, then A2’s 700',
    );

    // The counter: above the cloud's highest.
    final top = [
      for (final p in cloud.tables['payments']!.values)
        receiptSerial(p['receipt_number']! as String),
    ].reduce((a, b) => a > b ? a : b);
    expect(report.counterAfter, top + 1);
    final counter = await env.db.select(env.db.receiptCounter).getSingle();
    expect(counter.nextNumber, top + 1);

    // Behind cleared, audited, the marks raised; the code used up.
    expect(engine.status.phase, isNot(SyncPhase.behind));
    expect(await SyncStore(env.db).behind(), isNull);
    final audit = await env.auditFor('desk.restore_caught_up');
    expect(audit, hasLength(1));
    expect(audit.single.userId, owner.id);
    final i = await inspect();
    expect(i.mark!.figures, i.live!.figures);
    expect(i.secondMark!.figures, i.live!.figures);
    expect(cloud.catchUpOpenUntil, isNull, reason: 'finished');

    // Sync carries on: a new guest goes up, no receipt number twice.
    await env.checkIn(await bed(env, 'A3'), by: await supervisorOf(env));
    await engine.syncNow();
    expect(engine.status.phase, SyncPhase.online);
    expect(engine.status.problem, isNull);
    expect(await SyncStore(env.db).unsent(limit: 10), isEmpty);
    final numbers = [
      for (final p in cloud.tables['payments']!.values) p['receipt_number'],
    ];
    expect(numbers.toSet(), hasLength(numbers.length));
    expect(numbers, hasLength(3));
    await close(env, engine);

    // The next start passes every guard.
    final (again, engine2) = await open(nairobiInstant(2026, 11, 24, 10, 30));
    expect(
      judgeStartup(
        await inspect(),
        build: AppBuild.current,
        schemaVersion: latestSchemaVersion,
      ),
      isA<StartOk>(),
    );
    expect(await engine2.checkCloud(), isNull);
    await close(again, engine2);
  });

  test('a second run does nothing: the desk isn’t behind, and the code is '
      'used', () async {
    final (env, engine) = await behind();
    final code = cloud.newCatchUpCode();
    await engine.catchUp(
      by: env.owner!,
      password: testOwner.password,
      code: code,
    );
    final asks = cloud.ownRowsAsks;
    await expectLater(
      engine.catchUp(by: env.owner!, password: testOwner.password, code: code),
      throwsA(isA<CatchUpNotNeeded>()),
    );
    expect(cloud.ownRowsAsks, asks);
    await expectLater(
      cloud.openCatchUp(code),
      throwsA(
        isA<CatchUpCodeRefused>().having(
          (e) => e.problem,
          'problem',
          CatchUpCodeProblem.used,
        ),
      ),
    );
    expect(await env.auditFor('desk.restore_caught_up'), hasLength(1));
    await close(env, engine);
  });

  test('rows already here are left alone: bringing the same rows twice '
      'changes nothing', () async {
    final (env, engine) = await behind();
    await engine.catchUp(
      by: env.owner!,
      password: testOwner.password,
      code: cloud.newCatchUpCode(),
    );
    final before = {
      for (final t in [...SyncStore.deskTables, ...SyncStore.ownerTables])
        t: await deskRows(env, t),
    };
    final again = await RestoredRows(env.db)
        .apply(cloudRows(await env.db.deviceId()));
    expect(again.added.values.fold(0, (a, b) => a + b), 0);
    expect(again.updated.values.fold(0, (a, b) => a + b), 0);
    for (final t in before.keys) {
      expect(await deskRows(env, t), before[t], reason: t);
    }
    await close(env, engine);
  });

  group('refused, nothing written, still behind:', () {
    Future<void> refused(
      TestEnv env,
      SyncEngine engine,
      Future<void> Function() attempt,
      Matcher error,
    ) async {
      final before = await payments(env);
      await expectLater(attempt(), throwsA(error));
      expect(await payments(env), before);
      expect(engine.status.phase, SyncPhase.behind);
      expect(await SyncStore(env.db).behind(), isNotNull);
      expect(await env.auditFor('desk.restore_caught_up'), isEmpty);
    }

    Matcher codeRefused(CatchUpCodeProblem problem, {int? triesLeft}) =>
        isA<CatchUpCodeRefused>()
            .having((e) => e.problem, 'problem', problem)
            .having((e) => e.triesLeft, 'triesLeft', triesLeft ?? anything);

    test(
      'a wrong code, with the tries left; the right one still works',
      () async {
        final (env, engine) = await behind();
        final code = cloud.newCatchUpCode();
        await refused(
          env,
          engine,
          () => engine.catchUp(
            by: env.owner!,
            password: testOwner.password,
            code: '000001',
          ),
          codeRefused(CatchUpCodeProblem.wrong, triesLeft: 4),
        );
        expect(cloud.ownRowsAsks, 0);
        await engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: code,
        );
        expect(engine.status.phase, isNot(SyncPhase.behind));
        await close(env, engine);
      },
    );

    test(
      'the fifth wrong try kills the code: the right one is then refused',
      () async {
        final (env, engine) = await behind();
        final code = cloud.newCatchUpCode();
        for (var left = 4; left >= 1; left--) {
          await refused(
            env,
            engine,
            () => engine.catchUp(
              by: env.owner!,
              password: testOwner.password,
              code: '000001',
            ),
            codeRefused(CatchUpCodeProblem.wrong, triesLeft: left),
          );
        }
        await refused(
          env,
          engine,
          () => engine.catchUp(
            by: env.owner!,
            password: testOwner.password,
            code: '000001',
          ),
          codeRefused(CatchUpCodeProblem.used),
        );
        await refused(
          env,
          engine,
          () => engine.catchUp(
            by: env.owner!,
            password: testOwner.password,
            code: code,
          ),
          codeRefused(CatchUpCodeProblem.used),
        );
        await close(env, engine);
      },
    );

    test('a code older than 30 minutes', () async {
      final (env, engine) = await behind();
      final code = cloud.newCatchUpCode();
      env.clock.set(env.clock.now().add(const Duration(minutes: 31)));
      await refused(
        env,
        engine,
        () => engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: code,
        ),
        codeRefused(CatchUpCodeProblem.expired),
      );
      await close(env, engine);
    });

    test('no code made for this desk', () async {
      final (env, engine) = await behind();
      await refused(
        env,
        engine,
        () => engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: '123456',
        ),
        codeRefused(CatchUpCodeProblem.none),
      );
      await close(env, engine);
    });

    test('anyone but the owner, before the cloud is asked', () async {
      final (env, engine) = await behind();
      final code = cloud.newCatchUpCode();
      await refused(
        env,
        engine,
        () async => engine.catchUp(
          by: await supervisorOf(env),
          password: testOwner.password,
          code: code,
        ),
        isA<NotPermitted>(),
      );
      expect(cloud.ownRowsAsks, 0);
      await close(env, engine);
    });

    test('the owner’s password wrong (the cloud checks it)', () async {
      final (env, engine) = await behind();
      final code = cloud.newCatchUpCode();
      await refused(
        env,
        engine,
        () => engine.catchUp(by: env.owner!, password: 'not-it', code: code),
        isA<CloudSignInRefused>(),
      );
      await close(env, engine);
    });

    test('offline', () async {
      final (env, engine) = await behind();
      final code = cloud.newCatchUpCode();
      cloud.offline = true;
      await refused(
        env,
        engine,
        () => engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: code,
        ),
        isA<CloudOffline>(),
      );
      await close(env, engine);
    });

    test('the network drops halfway through the rows; a retry with the same '
        'code then finishes', () async {
      final (env, engine) = await behind();
      final code = cloud.newCatchUpCode();
      cloud.goOfflineAfter = 6;
      await refused(
        env,
        engine,
        () => engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: code,
        ),
        isA<CloudOffline>(),
      );
      expect(cloud.ownRowsAsks, greaterThan(0));
      cloud.offline = false;
      await engine.catchUp(
        by: env.owner!,
        password: testOwner.password,
        code: code,
      );
      expect(engine.status.phase, isNot(SyncPhase.behind));
      await close(env, engine);
    });

    test('a receipt number given here and not sent, which the cloud holds '
        'for another payment: refused (guards-4 sorts it out)', () async {
      final (env, engine) = await behind();
      cloud.offline = true;
      await env.checkIn(await bed(env, 'A9'), by: await supervisorOf(env));
      cloud.offline = false;
      await refused(
        env,
        engine,
        () => engine.catchUp(
          by: env.owner!,
          password: testOwner.password,
          code: cloud.newCatchUpCode(),
        ),
        isA<CatchUpClash>().having(
          (e) => e.clashes.single,
          'clash',
          contains('Receipt R-'),
        ),
      );
      await close(env, engine);
    });
  });

  group('a dead disk: a fresh install takes the desk back', () {
    /// A new disk: an empty data folder, no backups, no key; the app opens
    /// a fresh file (the seed only) with nobody set up.
    Future<(TestEnv, SyncEngine)> freshInstall() async {
      data = '${root.path}${Platform.pathSeparator}new-disk';
      second = '${root.path}${Platform.pathSeparator}new-local';
      Directory(data).createSync(recursive: true);
      secrets = MemoryDeskSecretStore();
      return open(nairobiInstant(2026, 11, 24, 9, 51));
    }

    test('with the owner’s email, password and the technician’s code: the '
        'old device id, everything the cloud has, the owner able to sign '
        'in, everyone else disabled with no password; sync carries on with '
        'no receipt number twice', () async {
      final oldDevice = cloud.devices.keys.single;
      final (env, engine) = await freshInstall();
      expect(await env.db.deviceId(), isNot(oldDevice));
      final code = cloud.newCatchUpCode();

      final report = await engine.restoreFromCloud(
        code: code,
        ownerEmail: ' Owner@Lodging.test ',
        ownerPassword: testOwner.password,
        ownerPasswordHash: await env.hasher.hash(testOwner.password),
      );

      expect(await env.db.deviceId(), oldDevice);
      for (final MapEntry(key: table, value: rows) in cloudRows(
        oldDevice,
      ).entries) {
        final here = await deskRows(env, table);
        for (final row in rows) {
          final key = row[table == 'settings' ? 'key' : 'id']! as String;
          final mine = here[key];
          expect(mine, isNotNull, reason: '$table $key');
          if (table == 'users') continue;
          expect(
            {for (final k in mine!.keys) k: row[k]},
            mine,
            reason: '$table $key',
          );
        }
      }
      final users = {
        for (final u in await env.db.select(env.db.users).get()) u.username: u,
      };
      final owner = users[testOwner.username.toLowerCase()]!;
      expect(owner.isActive, isTrue);
      expect(owner.mustChangePassword, isFalse);
      expect(
        await env.hasher.verify(testOwner.password, owner.passwordHash),
        isTrue,
      );
      final supervisor = users['supervisor']!;
      expect(supervisor.isActive, isFalse);
      expect(supervisor.mustChangePassword, isTrue);
      expect(supervisor.passwordHash, restoredPasswordHash);
      expect(report.added['users'], 2);

      final shifts = ShiftRepository(env.db, env.audit);
      expect((await shifts.openShiftOnThisDevice())!.id, secondShift);
      final top = [
        for (final p in cloud.tables['payments']!.values)
          receiptSerial(p['receipt_number']! as String),
      ].reduce((a, b) => a > b ? a : b);
      expect(
        (await env.db.select(env.db.receiptCounter).getSingle()).nextNumber,
        top + 1,
      );
      final audit = (await env.auditFor('desk.restore_caught_up')).single;
      expect(audit.afterJson, contains('"dead_disk":true'));
      final i = await inspect();
      expect(i.mark!.figures, i.live!.figures);

      // The owner gives the supervisor a new password; the work goes on.
      env.owner = (await env.users.findByUsername(testOwner.username))!.account;
      final staff = (await env.users.findByUsername('supervisor'))!.account;
      final staffRepo = StaffRepository(env.db, env.audit, env.hasher);
      await staffRepo.resetPassword(env.owner!, staff.id, 'new-super-pass');
      await staffRepo.enableUser(env.owner!, staff.id);
      await env.checkIn(
        await bed(env, 'B1'),
        by: (await env.users.findByUsername('supervisor'))!.account,
      );
      await engine.syncNow();
      expect(engine.status.phase, SyncPhase.online);
      expect(await SyncStore(env.db).unsent(limit: 10), isEmpty);
      final numbers = [
        for (final p in cloud.tables['payments']!.values) p['receipt_number'],
      ];
      expect(numbers.toSet(), hasLength(numbers.length));
      expect(numbers, hasLength(3));
      expect(
        cloud.row('users', staff.id)!.containsKey('password_hash'),
        isFalse,
        reason: 'no password ever goes up',
      );
      await close(env, engine);
    });

    test('refused, nothing taken: a wrong password, a wrong code; then the '
        'right ones work', () async {
      final (env, engine) = await freshInstall();
      final fresh = await env.db.deviceId();
      final code = cloud.newCatchUpCode();
      Future<void> attempt(String password, String code) =>
          engine.restoreFromCloud(
            code: code,
            ownerEmail: testOwnerEmail,
            ownerPassword: password,
            ownerPasswordHash: 'unused',
          );
      await expectLater(
        attempt('not-it', code),
        throwsA(isA<CloudSignInRefused>()),
      );
      await expectLater(
        attempt(testOwner.password, '000001'),
        throwsA(
          isA<CatchUpCodeRefused>().having(
            (e) => e.problem,
            'problem',
            CatchUpCodeProblem.wrong,
          ),
        ),
      );
      expect(await env.db.deviceId(), fresh);
      expect(await env.db.select(env.db.users).get(), isEmpty);
      await attempt(testOwner.password, code);
      expect(await env.db.select(env.db.users).get(), isNotEmpty);
      await close(env, engine);
    });

    test('not on a desk that already has people: refused', () async {
      final (env, engine) = await behind();
      await expectLater(
        engine.restoreFromCloud(
          code: cloud.newCatchUpCode(),
          ownerEmail: testOwnerEmail,
          ownerPassword: testOwner.password,
          ownerPasswordHash: 'unused',
        ),
        throwsA(isA<CatchUpNotNeeded>()),
      );
      await close(env, engine);
    });
  });

  test('the permission is the owner’s alone', () {
    expect(permissionMap[Permission.catchUpWithCloud], {Role.owner});
  });
}
