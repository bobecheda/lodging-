import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/sync/desk_secret_store.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';

import '../../../helpers/fake_cloud.dart';
import '../../../helpers/fixtures.dart';

/// A dead disk (story/desk-db-guards-3): the first-run screen of a fresh
/// install offers to bring the desk back from the cloud with the owner's
/// email and password and the technician's code.
void main() {
  late FakeCloud cloud;
  late TestEnv fresh;

  setUp(() async {
    // The old desk: set up, connected, a guest in, all sent; then its disk
    // dies.
    final old = TestEnv();
    old.clock.set(nairobiInstant(2026, 11, 11, 10));
    final supervisor = await old.createFirstSupervisor(testSetup);
    cloud = FakeCloud(serverNow: () => old.clock.now());
    final engine = SyncEngine(
      db: old.db,
      audit: old.audit,
      cloud: cloud,
      secrets: MemoryDeskSecretStore(),
      clock: old.clock,
    );
    await engine.start();
    await engine.connect(
      owner: old.owner!,
      installCode: 'ABCD-EFGH-JKLM',
      ownerEmail: testOwnerEmail,
      password: testOwner.password,
    );
    final room = await RoomsRepository(old.db, old.audit).createRoom(
      supervisor,
      const NewRoom(
        number: 'A1',
        floor: null,
        notes: null,
        bedACategoryId: SeedIds.deluxe,
        bedBCategoryId: null,
      ),
    );
    await old.checkIn(room.beds.single.id, by: supervisor);
    await engine.syncNow();
    await engine.dispose();
    await old.close();

    fresh = TestEnv();
    fresh.clock.set(nairobiInstant(2026, 11, 24, 9));
    cloud.serverNow = () => fresh.clock.now();
    fresh.cloud = cloud;
  });
  tearDown(() => fresh.close());

  Future<void> fill(WidgetTester tester, String password, String code) async {
    await tester.enterText(
      find.byKey(const ValueKey('setup.restore.email')),
      testOwnerEmail,
    );
    await tester.enterText(
      find.byKey(const ValueKey('setup.restore.password')),
      password,
    );
    await tester.enterText(
      find.byKey(const ValueKey('setup.restore.code')),
      code,
    );
    await tapKey(tester, 'setup.restore.submit');
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester, String key) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  testWidgets('the owner brings the desk back: refused in plain words, then '
      'sign-in, saying what came back', (tester) async {
    final app = await pumpDeskApp(tester, fresh);
    expect(locationOf(app), Routes.setup);
    await tapKey(tester, 'setup.restore');
    await tester.pumpAndSettle();
    expect(find.text('Bring this desk back from the cloud'), findsOneWidget);
    final code = cloud.newCatchUpCode();

    await fill(tester, 'not-it', code);
    expect(
      find.textContaining('The cloud didn’t accept the owner’s password'),
      findsOneWidget,
    );
    // Only the field that was wrong is emptied.
    expect(fieldText(tester, 'setup.restore.code'), code);
    expect(fieldText(tester, 'setup.restore.password'), isEmpty);
    await fill(tester, testOwner.password, '999999');
    expect(find.text('That code isn’t right. 4 tries left.'), findsOneWidget);
    expect(fieldText(tester, 'setup.restore.code'), isEmpty);
    expect(fieldText(tester, 'setup.restore.password'), testOwner.password);
    expect(locationOf(app), Routes.setup);

    await fill(tester, testOwner.password, code);
    expect(locationOf(app), Routes.login);
    expect(find.byKey(const ValueKey('login.caughtUp')), findsOneWidget);
    expect(find.textContaining('1 person came back without'), findsOneWidget);
    expect(await fresh.auditFor('desk.restore_caught_up'), hasLength(1));

    await signInAs(tester, testOwner.username, testOwner.password);
    expect(locationOf(app), Routes.today);
  });

  for (final size in deskSizes) {
    testWidgets('the form fits at ${size.width.toInt()}×'
        '${size.height.toInt()}', (tester) async {
      await pumpDeskApp(tester, fresh, size: size);
      await tapKey(tester, 'setup.restore');
      await tester.pumpAndSettle();
      await fill(tester, testOwner.password, '999999');
      expect(find.byKey(const ValueKey('setup.restore.error')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
