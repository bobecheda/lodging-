import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/sync/desk_behind.dart';
import 'package:lodging_pos/core/sync/sync_store.dart';
import 'package:lodging_pos/core/app_version.dart';
import 'package:lodging_pos/core/database/desk_meta.dart';
import 'package:lodging_pos/core/database/desk_startup.dart';
import 'package:lodging_pos/features/backup/data/restore_acceptance.dart';

import '../../../helpers/fake_cloud.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/recording_marks.dart';

/// Accepting an older backup as the live database (story/desk-db-guards,
/// docs/backup-restore.md "Restoring an older backup"): the owner only,
/// never on a desk that has synced (until the cloud check), and the
/// receipt counter moves past every number already printed.
void main() {
  late TestEnv env;
  setUp(() => env = TestEnv());
  tearDown(() => env.close());

  final t0 = DateTime.utc(2026, 11, 24, 4, 20);
  DatabaseFigures figures({int stays = 30, String receipt = 'R-000050'}) =>
      DatabaseFigures(
        schemaVersion: 11,
        stays: stays,
        payments: stays,
        auditEntries: 700,
        lastReceipt: receipt,
        lastAuditAt: t0,
      );

  OlderThanBackup refusal({bool connected = false, int next = 51}) =>
      OlderThanBackup(
        LiveFile(
          figures: figures(),
          everConnected: connected,
          nextReceiptNumber: next,
        ),
        HighWaterMark(
          backupName: 'lodging_pos-2026-11-24-0720.sqlite',
          takenAt: t0,
          figures: figures(stays: 42, receipt: 'R-000061'),
          build: AppBuild.current.stamp,
        ),
      );

  group('accepting', () {
    late RecordingMarks marks;
    late bool deskConnected;
    late RestoreAcceptance acceptance;

    setUp(() async {
      await env.createFirstSupervisor(testSetup);
      final owner = await env.users.findByUsername('owner');
      marks = RecordingMarks();
      deskConnected = false;
      acceptance = RestoreAcceptance(
        readOwner: () async => RestoreOwner(
          id: owner!.account.id,
          passwordHash: owner.passwordHash,
          isActive: true,
        ),
        hasher: env.hasher,
        deskConnected: () async => deskConnected,
        marks: marks,
        clock: env.clock,
      );
    });

    test('the owner’s password and the last paper receipt: a pending '
        'restore whose counter passes every number printed', () async {
      await acceptance.accept(
        refusal(),
        password: 'owner-pass',
        lastPaperReceipt: 'R-000064',
      );
      final mark = marks.replaced.single;
      expect(mark.figures, figures()); // the restored file is the new mark
      final pending = mark.pendingRestore!;
      expect(pending.acceptedBy, env.owner!.id);
      expect(pending.counterFloor, 65); // past the paper's 64
      expect(pending.previous.stays, 42);
    });

    test('the floor is never below the last backup’s receipt', () async {
      await acceptance.accept(
        refusal(),
        password: 'owner-pass',
        lastPaperReceipt: '55',
      );
      expect(
        marks.replaced.single.pendingRestore!.counterFloor,
        62,
      ); // R-000061 + 1
    });

    test('a wrong password: refused, nothing written', () async {
      await expectLater(
        acceptance.accept(refusal(), password: 'nope', lastPaperReceipt: '64'),
        throwsA(isA<RestoreRefused>()),
      );
      expect(marks.replaced, isEmpty);
    });

    test('no paper receipt number: refused', () async {
      await expectLater(
        acceptance.accept(
          refusal(),
          password: 'owner-pass',
          lastPaperReceipt: ' ',
        ),
        throwsA(isA<RestoreRefused>()),
      );
    });

    test(
      'a build without cloud keys can’t check the cloud: a desk that '
      'has synced waits (the file says so, or the desk has its key)',
      () async {
        await expectLater(
          acceptance.accept(
            refusal(connected: true),
            password: 'owner-pass',
            lastPaperReceipt: '64',
          ),
          throwsA(isA<RestoreNeedsCloud>()),
        );
        deskConnected = true;
        await expectLater(
          acceptance.accept(
            refusal(),
            password: 'owner-pass',
            lastPaperReceipt: '64',
          ),
          throwsA(isA<RestoreNeedsCloud>()),
        );
        expect(marks.replaced, isEmpty);
      },
    );
  });

  group('a desk that has synced: the cloud check (story/restore-cloud-'
      'check)', () {
    late FakeCloud cloud;
    late RecordingMarks marks;
    late RestoreAcceptance acceptance;
    const device = 'desk-device-1';

    setUp(() async {
      await env.createFirstSupervisor(testSetup);
      final owner = await env.users.findByUsername('owner');
      cloud = FakeCloud()
        ..ownerEmail = 'owner@example.com'
        ..ownerPassword = 'cloud-pass';
      marks = RecordingMarks();
      acceptance = RestoreAcceptance(
        readOwner: () async => RestoreOwner(
          id: owner!.account.id,
          passwordHash: owner.passwordHash,
          isActive: true,
        ),
        hasher: env.hasher,
        deskConnected: () async => true,
        marks: marks,
        clock: env.clock,
        cloud: cloud,
      );
    });

    OlderThanBackup synced({String? ownerEmail = 'owner@example.com'}) =>
        OlderThanBackup(
          LiveFile(
            figures: figures(),
            everConnected: true,
            nextReceiptNumber: 51,
            deviceId: device,
            ownerEmail: ownerEmail,
          ),
          HighWaterMark(
            backupName: 'lodging_pos-2026-11-24-0720.sqlite',
            takenAt: t0,
            figures: figures(stays: 42, receipt: 'R-000061'),
            build: AppBuild.current.stamp,
          ),
        );

    void inCloud(String table, Map<String, Object?> row) =>
        cloud.tables.putIfAbsent(table, () => {})[row['id']! as String] = row;

    test('nothing newer in the cloud: accepted with the cloud password; the '
        'counter passes the cloud’s highest number for this desk', () async {
      inCloud('audit_log', {
        'id': 'a1',
        'device_id': device,
        'created_at': t0.toIso8601String(),
      });
      inCloud('payments', {
        'id': 'p1',
        'device_id': device,
        'receipt_number': 'R-000070',
      });
      // Another desk's numbers don't count.
      inCloud('payments', {
        'id': 'p2',
        'device_id': 'other-desk',
        'receipt_number': 'R-000900',
      });
      await acceptance.accept(
        synced(),
        password: 'cloud-pass',
        lastPaperReceipt: 'R-000064',
      );
      final pending = marks.replaced.single.pendingRestore!;
      expect(pending.counterFloor, 71);
      expect(pending.cloudChecked, isTrue);
      expect(cloud.ownerSignedIn, isFalse, reason: 'signed out again');
    });

    test('the cloud has an entry from this desk after the backup: accepted, '
        'to be brought back (story/desk-db-guards-3): the file will open '
        'behind the cloud', () async {
      final later = t0.add(const Duration(minutes: 5));
      inCloud('audit_log', {
        'id': 'a2',
        'device_id': device,
        'created_at': later.toIso8601String(),
      });
      inCloud('payments', {
        'id': 'p1',
        'device_id': device,
        'receipt_number': 'R-000070',
      });
      await acceptance.accept(
        synced(),
        password: 'cloud-pass',
        lastPaperReceipt: '64',
      );
      final pending = marks.replaced.single.pendingRestore!;
      expect(pending.cloudNewerAt, later);
      expect(pending.cloudTopReceipt, 'R-000070');
      expect(pending.counterFloor, 71);
      final again = PendingRestore.fromJson(pending.toJson());
      expect(again.cloudNewerAt, later);
      expect(again.cloudTopReceipt, 'R-000070');
    });

    test('offline: it waits; a wrong password: refused', () async {
      cloud.offline = true;
      await expectLater(
        acceptance.accept(
          synced(),
          password: 'cloud-pass',
          lastPaperReceipt: '64',
        ),
        throwsA(
          isA<RestoreRefused>().having(
            (e) => e.message,
            'message',
            contains('internet'),
          ),
        ),
      );
      cloud.offline = false;
      await expectLater(
        acceptance.accept(
          synced(),
          password: 'owner-pass',
          lastPaperReceipt: '64',
        ),
        throwsA(isA<RestoreRefused>()),
      );
      expect(marks.replaced, isEmpty);
    });

    test('the file doesn’t know the owner’s email: it asks for it', () async {
      await expectLater(
        acceptance.accept(
          synced(ownerEmail: null),
          password: 'cloud-pass',
          lastPaperReceipt: '64',
        ),
        throwsA(isA<RestoreNeedsEmail>()),
      );
      await acceptance.accept(
        synced(ownerEmail: null),
        password: 'cloud-pass',
        lastPaperReceipt: '64',
        ownerEmail: 'owner@example.com',
      );
      expect(marks.replaced, hasLength(1));
    });
  });

  group('applying it once the file opens', () {
    test(
      'raises the counter, audits it, then clears the pending part',
      () async {
        await env.createFirstSupervisor(testSetup);
        final mark = HighWaterMark(
          backupName: 'restore accepted',
          takenAt: t0,
          figures: figures(),
          build: AppBuild.current.stamp,
          pendingRestore: PendingRestore(
            acceptedBy: env.owner!.id,
            acceptedAt: t0,
            counterFloor: 65,
            previous: figures(stays: 42, receipt: 'R-000061'),
          ),
        );
        final marks = RecordingMarks();
        await applyPendingRestore(env.db, env.audit, mark, marks: marks);
        expect(await raiseReceiptCounter(env.db, 1), (65, 65));
        final audit = (await env.auditFor('database.restore_accepted')).single;
        expect(audit.userId, env.owner!.id);
        expect(audit.afterJson, contains('"counter_before":1'));
        expect(audit.afterJson, contains('"counter_after":65'));
        expect(marks.replaced.single.pendingRestore, isNull);
        expect(marks.replaced.single.figures, figures());
        expect(await SyncStore(env.db).behind(), isNull);
      },
    );

    test('the cloud had newer records: the file opens behind it, audited, '
        'so the owner brings them back (story/desk-db-guards-3)', () async {
      await env.createFirstSupervisor(testSetup);
      final later = t0.add(const Duration(minutes: 5));
      final mark = HighWaterMark(
        backupName: 'restore accepted',
        takenAt: t0,
        figures: figures(),
        build: AppBuild.current.stamp,
        pendingRestore: PendingRestore(
          acceptedBy: env.owner!.id,
          acceptedAt: t0,
          counterFloor: 71,
          previous: figures(stays: 42, receipt: 'R-000061'),
          cloudChecked: true,
          cloudNewerAt: later,
          cloudTopReceipt: 'R-000070',
        ),
      );
      await applyPendingRestore(
        env.db,
        env.audit,
        mark,
        marks: RecordingMarks(),
      );
      final behind = (await SyncStore(env.db).behind())!;
      expect(behind.reasons, [BehindReason.newerThanBackup]);
      expect(behind.cloudLastAuditAt, later);
      expect(behind.cloudTopReceipt, 'R-000070');
      expect(behind.lines().single, contains('newer than the backup'));
      expect(await env.auditFor('desk.behind_cloud'), hasLength(1));
      expect(await env.auditFor('database.restore_accepted'), hasLength(1));
    });
  });
}
