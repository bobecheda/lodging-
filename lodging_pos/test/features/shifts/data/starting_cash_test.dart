import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/auth/permissions.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/shifts/data/drawer_repository.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';
import 'package:lodging_pos/features/shifts/domain/cash_page.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';

import '../../../helpers/fixtures.dart';

/// The starting cash (Story B1; v2 PR 7b, decision 5): counted once, by the
/// supervisor or the owner, co-signed by a receptionist when one exists.
/// The co-signer goes in the `drawer.start` audit entry (the desk's and the
/// cloud's rule keeps `present_user` empty on a start row).
void main() {
  late TestEnv env;
  late UserAccount owner;
  late UserAccount supervisor;
  late DrawerRepository drawer;
  late ShiftRepository shifts;

  setUp(() async {
    env = TestEnv();
    env.clock.set(nairobiInstant(2026, 11, 16, 7));
    supervisor = await env.createFirstSupervisor(testSetup);
    owner = env.owner!;
    drawer = DrawerRepository(env.db, env.audit, env.hasher, env.clock);
    shifts = ShiftRepository(env.db, env.audit);
  });
  tearDown(() => env.close());

  Future<List<DrawerEventRow>> starts() => (env.db.select(
    env.db.drawerEvents,
  )..where((d) => d.kind.equals('start'))).get();

  group('with no receptionist yet', () {
    test('no co-sign: the supervisor counts it alone', () async {
      expect(await drawer.startCosigners(), isEmpty);
      await drawer.startDrawer(supervisor, counted: 2000);
      final row = (await starts()).single;
      expect(
        (row.counted, row.countedBy, row.presentUser),
        (2000, supervisor.id, null),
      );
      final audit = (await env.auditFor('drawer.start')).single;
      expect(jsonDecode(audit.afterJson), isNot(contains('cosigned_by')));
    });

    test('a receptionist can’t count it', () async {
      final mary = await env.addReceptionist('mary');
      await expectLater(
        drawer.startDrawer(mary, counted: 2000),
        throwsA(isA<NotPermitted>()),
      );
    });
  });

  group('with a receptionist', () {
    late UserAccount mary;

    setUp(() async {
      mary = await env.addReceptionist('mary');
      // Never co-signers: a disabled receptionist, another supervisor.
      await env.addReceptionist('tom', isActive: false);
      await env.addSupervisor('ann');
    });

    test('only active receptionists may co-sign', () async {
      expect([for (final u in await drawer.startCosigners()) u.id], [mary.id]);
      expect(can(mary, Permission.cosignStartingCash), isTrue);
      expect(can(supervisor, Permission.cosignStartingCash), isFalse);
      expect(can(owner, Permission.cosignStartingCash), isFalse);
      final ann = (await env.users.findByUsername('ann'))!.account;
      final tom = (await env.users.findByUsername('tom'))!.account;
      for (final (who, password) in [
        (ann.id, 'super-pass'),
        (tom.id, 'desk-pass'),
        (owner.id, testOwner.password),
      ]) {
        await expectLater(
          drawer.cosign(
            supervisor,
            presentUserId: who,
            password: password,
            forStart: true,
          ),
          throwsA(
            isA<CosignRefused>().having(
              (e) => e.message,
              'message',
              'Choose who is at the desk.',
            ),
          ),
          reason: who,
        );
      }
    });

    test('the count needs her co-sign', () async {
      await expectLater(
        drawer.startDrawer(supervisor, counted: 2000),
        throwsA(isA<CosignRefused>()),
      );
      expect(await starts(), isEmpty);
    });

    test('a wrong password is refused and audited', () async {
      await expectLater(
        drawer.cosign(
          supervisor,
          presentUserId: mary.id,
          password: 'wrong',
          forStart: true,
        ),
        throwsA(
          isA<CosignRefused>().having(
            (e) => e.message,
            'message',
            'That password isn’t right.',
          ),
        ),
      );
      expect(await env.auditFor('drawer.cosign_failed'), hasLength(1));
    });

    test('co-signed: the co-signer is in the drawer.start audit entry and '
        'History shows her as present', () async {
      final token = await drawer.cosign(
        supervisor,
        presentUserId: mary.id,
        password: 'desk-pass',
        forStart: true,
      );
      await drawer.startDrawer(supervisor, counted: 2000, token: token);
      final row = (await starts()).single;
      expect(row.presentUser, isNull, reason: 'the start row’s rule');
      final audit = (await env.auditFor('drawer.start')).single;
      expect((jsonDecode(audit.afterJson) as Map)['cosigned_by'], mary.id);
      final start = (await shifts.drawerChain(supervisor))
          .whereType<DrawerStarted>()
          .single;
      expect(start.present, 'Desk MARY');
      expect(historyRowOf(start).detail, [
        ('Counted by', 'Grace Supervisor'),
        ('Present', 'Desk MARY'),
      ]);
    });

    test('a co-sign is used once, and a check’s co-sign can’t count the '
        'starting cash', () async {
      final token = await drawer.cosign(
        supervisor,
        presentUserId: mary.id,
        password: 'desk-pass',
        forStart: true,
      );
      final check = await drawer.cosign(
        supervisor,
        presentUserId: mary.id,
        password: 'desk-pass',
      );
      await expectLater(
        drawer.startDrawer(supervisor, counted: 2000, token: check),
        throwsA(isA<CosignRefused>()),
      );
      await drawer.startDrawer(supervisor, counted: 2000, token: token);
      await expectLater(
        drawer.recordCount(
          supervisor,
          token,
          kind: DrawerCountKind.check,
          firstCount: 2000,
        ),
        throwsA(isA<CosignRefused>()),
      );
    });

    test('once: a second attempt is refused', () async {
      await env.startDrawer(counted: 2000, by: supervisor);
      final token = await drawer.cosign(
        owner,
        presentUserId: mary.id,
        password: 'desk-pass',
        forStart: true,
      );
      await expectLater(
        drawer.startDrawer(owner, counted: 5000, token: token),
        throwsA(
          isA<DrawerRefused>().having(
            (e) => e.message,
            'message',
            'The starting cash is already counted.',
          ),
        ),
      );
      expect(await starts(), hasLength(1));
    });

    test('a negative count is refused, as at any count', () async {
      final token = await drawer.cosign(
        supervisor,
        presentUserId: mary.id,
        password: 'desk-pass',
        forStart: true,
      );
      await expectLater(
        drawer.startDrawer(supervisor, counted: -1, token: token),
        throwsA(
          isA<DrawerRefused>().having(
            (e) => e.message,
            'message',
            'The count can’t be negative.',
          ),
        ),
      );
    });
  });
}
