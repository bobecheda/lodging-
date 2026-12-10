import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/startup/catch_up.dart';
import 'package:lodging_pos/core/auth/permissions.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/sync/restored_rows.dart';
import 'package:lodging_pos/features/bed_board/data/bed_board_repository.dart';
import 'package:lodging_pos/features/bed_board/data/bed_checks.dart';
import 'package:lodging_pos/features/owner_app/domain/owner_more.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';

import '../../../helpers/fixtures.dart';

/// A bed let here and in the cloud before a restore was caught up
/// (story/desk-db-guards-4): red on the board until someone at the desk
/// has checked who is in it.
void main() {
  late TestEnv env;
  late UserAccount supervisor;
  late String bedId;

  const warning =
      'Bed B1 was let here and in the cloud. The guest checked in Tue 24 '
      'Nov 09:40 (here) keeps it; the stay from Wed 11 Nov 11:06 was '
      'closed. Check who is in the bed.';

  setUp(() async {
    env = TestEnv();
    supervisor = await env.createFirstSupervisor(testSetup);
    final room = await RoomsRepository(env.db, env.audit).createRoom(
      supervisor,
      const NewRoom(
        number: 'B1',
        floor: null,
        notes: null,
        bedACategoryId: SeedIds.deluxe,
        bedBCategoryId: null,
      ),
    );
    bedId = room.beds.single.id;
    // As a catch-up leaves it.
    await (env.db.update(env.db.beds)..where((b) => b.id.equals(bedId))).write(
      BedsCompanion(
        restoreWarning: const Value(warning),
        updatedAt: Value(env.clock.now().add(const Duration(minutes: 1))),
      ),
    );
  });
  tearDown(() => env.close());

  Future<String?> warningOnBoard() async => (await BedBoardRepository(
    env.db,
  ).watchBoard().first).single.beds.single.restoreWarning;

  test('the board carries the warning; Checked clears it, audited with the '
      'warning kept; a second Checked does nothing', () async {
    expect(await warningOnBoard(), warning);
    final receptionist = await env.addReceptionist('wanjiru');
    await BedChecks(env.db, env.audit).checked(receptionist, bedId);
    expect(await warningOnBoard(), isNull);
    final entry = (await env.auditFor('bed.restore_checked')).single;
    expect(entry.userId, receptionist.id);
    expect(entry.beforeJson, contains('Check who is in the bed'));
    await BedChecks(env.db, env.audit).checked(receptionist, bedId);
    expect(await env.auditFor('bed.restore_checked'), hasLength(1));
  });

  test('the desk clears it; the owner can’t', () async {
    expect(can(supervisor, Permission.checkRestoredBed), isTrue);
    final owner = (await env.users.findByUsername(testOwner.username))!.account;
    expect(
      () => BedChecks(env.db, env.audit).checked(owner, bedId),
      throwsA(isA<NotPermitted>()),
    );
    expect(await warningOnBoard(), warning);
  });

  test('the phone’s audit trail says what each catch-up fix was', () {
    for (final action in [
      'restore.receipt_renumbered',
      'restore.shift_after_restore',
      'restore.bed_let_twice',
      'restore.changed_both',
      'bed.restore_checked',
      'desk.restore_caught_up',
    ]) {
      expect(auditLabel(action), isNot(action), reason: action);
    }
  });

  test('the sign-in note lists what was sorted out, one line each', () {
    const report = CatchUpReport(
      added: {'payments': 2},
      updated: {'beds': 1},
      counterBefore: 2,
      counterAfter: 4,
      fixes: [
        'Receipt R-000002 was given here and in the cloud to different '
            'payments: this PC’s is now R-000003 (printed as R-000002).',
        warning,
      ],
    );
    final text = caughtUpText(report);
    expect(text, startsWith('The records are back from the cloud: 2 added'));
    expect(text, contains('\n• Receipt R-000002'));
    expect(text, contains('\n• Bed B1'));
    expect(
      caughtUpText(
        const CatchUpReport(
          added: {},
          updated: {},
          counterBefore: 1,
          counterAfter: 1,
        ),
      ),
      isNot(contains('sorted out')),
    );
  });
}
