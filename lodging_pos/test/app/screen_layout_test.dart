import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/sync/sync_engine.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/features/auth/domain/setup.dart';
import 'package:lodging_pos/features/auth/presentation/idle_lock.dart';
import 'package:lodging_pos/features/backup/data/backup_service.dart';
import 'package:lodging_pos/features/backup/domain/backup.dart';
import 'package:lodging_pos/features/backup/presentation/backup_providers.dart';
import 'package:lodging_pos/features/guests/data/guests_repository.dart';
import 'package:lodging_pos/features/guests/domain/guest.dart';
import 'package:lodging_pos/features/price_requests/data/price_requests_repository.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/refunds/data/refunds_repository.dart';

import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/seed.dart';
import 'package:lodging_pos/core/settings/settings_repository.dart';
import 'package:lodging_pos/features/setup/data/prices_repository.dart';
import 'package:lodging_pos/features/setup/data/rooms_repository.dart';
import 'package:lodging_pos/features/setup/data/staff_repository.dart';
import 'package:lodging_pos/features/setup/domain/rooms.dart';
import 'package:lodging_pos/features/voids/data/voids_repository.dart';
import 'package:lodging_pos/features/setup/presentation/widgets/room_table.dart';

import '../helpers/fake_cloud.dart';
import '../helpers/fixtures.dart';

/// Every screen at each desk width (1366×768, 1024×768 and 768×1024; v2
/// PR 3) with the real fonts: any overflow is reported as an error and
/// fails the test.
void main() {
  setUpAll(loadAppFonts);
  for (final size in deskSizes) {
    group('${size.width.toInt()}×${size.height.toInt()}', () => screens(size));
  }
}

void screens(Size size) {
  late TestEnv env;

  setUp(() => env = TestEnv());
  tearDown(() => env.close());

  Future<void> expectCleanLayout(
    WidgetTester tester,
    ProviderContainer app,
    String route,
    String visibleText,
  ) async {
    await tester.pumpAndSettle();
    expect(locationOf(app), route);
    expect(find.text(visibleText), findsWidgets);
    expect(tester.takeException(), isNull);
    expect(tester.view.physicalSize, size);
  }

  Future<void> withOwner() async =>
      env.createFirstSupervisor(testSetup).then((_) {});

  testWidgets('first-run setup', (tester) async {
    final app = await pumpDeskApp(tester, env, size: size);
    await expectCleanLayout(tester, app, Routes.setup, 'Set up this lodging');
  });

  testWidgets('first-run setup with every field error', (tester) async {
    final app = await pumpDeskApp(tester, env, size: size);
    await tapKey(tester, 'setup.submit');
    await expectCleanLayout(
      tester,
      app,
      Routes.setup,
      'Enter the lodging name',
    );
  });

  testWidgets('sign in', (tester) async {
    await withOwner();
    final app = await pumpDeskApp(tester, env, size: size);
    await expectCleanLayout(tester, app, Routes.login, 'Sign in');
  });

  testWidgets('sign in with a wrong password', (tester) async {
    await withOwner();
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'supervisor', 'wrong-pass');
    await expectCleanLayout(
      tester,
      app,
      Routes.login,
      'Wrong username or password. Try again.',
    );
  });

  testWidgets('lock screen after idle, shift kept', (tester) async {
    await withOwner();
    final desk = await env.addReceptionist('desk');
    await env.openShift(desk, startingCash: 1000);
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'desk', 'desk-pass');
    await tapKey(tester, 'shift.continue');
    env.clock.advance(const Duration(minutes: 10));
    await app.read(idleLockProvider.notifier).check();
    await expectCleanLayout(
      tester,
      app,
      Routes.login,
      'Screen locked after 10 minutes idle',
    );
  });

  testWidgets('lock screen after Lock screen', (tester) async {
    await withOwner();
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'supervisor', 'super-pass');
    await tapKey(tester, 'shell.lock');
    await expectCleanLayout(tester, app, Routes.login, 'Screen locked');
  });

  testWidgets('change password', (tester) async {
    await withOwner();
    await env.addReceptionist('fresh', mustChangePassword: true);
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'fresh', 'desk-pass');
    await expectCleanLayout(
      tester,
      app,
      Routes.changePassword,
      'Choose a new password',
    );
  });

  testWidgets('open shift, before the starting cash is counted', (
    tester,
  ) async {
    await withOwner();
    await env.addReceptionist('desk');
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'desk', 'desk-pass');
    await tapKey(tester, 'shift.submit');
    await expectCleanLayout(
      tester,
      app,
      Routes.shift,
      'The starting cash isn’t counted yet. Ask the supervisor.',
    );
  });

  testWidgets('resume shift', (tester) async {
    await withOwner();
    final desk = await env.addReceptionist('desk');
    await env.openShift(desk, startingCash: 2000);
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'desk', 'desk-pass');
    await expectCleanLayout(tester, app, Routes.shift, 'Continue my shift');
  });

  testWidgets('shift blocked by another receptionist', (tester) async {
    await withOwner();
    final desk = await env.addReceptionist('desk');
    await env.addReceptionist('tom');
    await env.openShift(desk, startingCash: 2000);
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'tom', 'desk-pass');
    await expectCleanLayout(
      tester,
      app,
      Routes.shift,
      'Desk’s shift must be closed first',
    );
  });

  testWidgets('desk shell: supervisor', (tester) async {
    await withOwner();
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'supervisor', 'super-pass');
    await expectCleanLayout(tester, app, Routes.home, 'Supervisor');
  });

  group('Wordmark (branding)', () {
    // The longest name settings allow (60), so the wordmark wraps.
    const longName =
        'Sunrise Lodge and Guest House, Kakamega Road, Nairobi West';
    Future<void> withLongName() async {
      expect(longName.length, lessThanOrEqualTo(60));
      await env.createFirstSupervisor(
        const SetupInput(
          fullName: 'Grace Supervisor',
          username: 'Supervisor',
          password: 'super-pass',
          confirmPassword: 'super-pass',
          lodgingName: longName,
        ),
      );
    }

    Finder wordmark() => find.byKey(const ValueKey('brand.wordmark'));

    testWidgets('sign in: the brand panel', (tester) async {
      await withLongName();
      final app = await pumpDeskApp(tester, env, size: size);
      await expectCleanLayout(tester, app, Routes.login, 'Sign in');
      expect(wordmark(), findsOne);
      expect(find.text('Lodging'), findsOne);
      expect(find.text('LOGO'), findsNothing);
    });

    testWidgets('the top bar (v2): the name alone, on one line, with the '
        'role under it', (tester) async {
      await withLongName();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await expectCleanLayout(tester, app, Routes.home, 'Supervisor');
      expect(
        find.descendant(of: wordmark(), matching: find.text(longName)),
        findsOne,
      );
      // Inside the 64 px bar, at most 200 wide after its 24 px padding
      // (and the menu button when the tabs don't fit).
      final rect = tester.getRect(wordmark());
      expect(rect.bottom, lessThanOrEqualTo(64));
      expect(rect.right, lessThanOrEqualTo(24 + 44 + 8 + 200));
    });

    testWidgets('the shift screen\'s top bar', (tester) async {
      await withLongName();
      await env.addReceptionist('desk');
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'desk', 'desk-pass');
      await expectCleanLayout(tester, app, Routes.shift, 'Open shift');
      expect(wordmark(), findsOne);
    });
  });

  testWidgets('desk shell: receptionist in a shift', (tester) async {
    await withOwner();
    final desk = await env.addReceptionist('desk');
    await env.openShift(desk, startingCash: 1000);
    final app = await pumpDeskApp(tester, env, size: size);
    await signInAs(tester, 'desk', 'desk-pass');
    await tapKey(tester, 'shift.continue');
    await expectCleanLayout(tester, app, Routes.home, 'Front desk');
    // The name and shift show beside the avatar unless the tabs collapsed.
    final collapsed = find
        .byKey(const ValueKey('shell.menu'))
        .evaluate()
        .isNotEmpty;
    expect(
      find.text('Shift since 22:00'),
      collapsed ? findsNothing : findsOneWidget,
    );
  });

  group('Rooms & beds (AD-2)', () {
    /// 12 rooms as on the artboard, a guest in Room 5 bed B, Room 13 closed.
    Future<void> seedTwelveRooms() async {
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final repo = RoomsRepository(env.db, env.audit);
      for (var n = 1; n <= 12; n++) {
        final room = await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: n <= 5 ? 'Ground' : 'First',
            notes: null,
            bedACategoryId: SeedIds.vip,
            bedBCategoryId: n.isEven || n == 5 ? SeedIds.deluxe : null,
          ),
        );
        if (n == 5) await env.checkIn(room.beds.last.id, by: supervisor);
      }
      final closed = await repo.createRoom(
        supervisor,
        const NewRoom(
          number: '13',
          floor: 'First',
          notes: null,
          bedACategoryId: SeedIds.normal,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      await repo.deactivateBed(supervisor, closed.beds.last.id);
      await repo.deactivateRoom(supervisor, closed.id);
    }

    Future<ProviderContainer> openRooms(WidgetTester tester) async {
      await withOwner();
      await seedTwelveRooms();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.adminRooms);
      return app;
    }

    testWidgets('table of 13 rooms', (tester) async {
      final app = await openRooms(tester);
      await expectCleanLayout(
        tester,
        app,
        Routes.adminRooms,
        '13 rooms · 19 beds active · 1 room closed',
      );
    });

    testWidgets('edit panel with guest blockers', (tester) async {
      final app = await openRooms(tester);
      await tapKey(tester, 'rooms.edit.5');
      await expectCleanLayout(
        tester,
        app,
        Routes.adminRooms,
        'Bed B has a guest right now. Check them out first.',
      );
    });

    testWidgets('edit panel for a closed room with a closed bed', (
      tester,
    ) async {
      final app = await openRooms(tester);
      // The table builds rows lazily; Room 13 is below the fold at 768px.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('rooms.edit.13')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(RoomTable),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapKey(tester, 'rooms.edit.13');
      await expectCleanLayout(tester, app, Routes.adminRooms, 'Reopen room');
    });

    testWidgets('add panel with two beds', (tester) async {
      final app = await openRooms(tester);
      await tapKey(tester, 'rooms.add');
      await tapKey(tester, 'choice.2');
      await expectCleanLayout(tester, app, Routes.adminRooms, 'Bed B category');
    });
  });

  group('Prices & settings (AD-3)', () {
    /// [before] runs once the data is in, before the app starts. The
    /// supervisor sees settings and read-only prices; [asOwner], the
    /// owner's Prices (editable, no settings).
    Future<ProviderContainer> openPrices(
      WidgetTester tester, {
      Future<void> Function(UserAccount supervisor)? before,
      bool asOwner = false,
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final owner = env.owner!;
      final prices = PricesRepository(env.db, env.audit);
      // Eight categories, one closed, some in use: a fuller table than seed.
      for (final (name, price) in [
        ('Family room', 1500),
        ('Dormitory', 300),
        ('Executive suite', 2500),
        ('Budget', 400),
      ]) {
        await prices.addCategory(owner, name: name, pricePerNight: price);
      }
      await prices.closeCategory(
        owner,
        (await prices.categories()).last.category.id,
      );
      await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '3',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.vip,
        ),
      );
      await before?.call(supervisor);
      final app = await pumpDeskApp(tester, env, size: size);
      if (asOwner) {
        await signInAs(tester, 'owner', 'owner-pass');
      } else {
        await signInAs(tester, 'supervisor', 'super-pass');
      }
      await tapNav(tester, Routes.adminPrices);
      return app;
    }

    testWidgets("the supervisor's prices (read-only) and settings", (
      tester,
    ) async {
      final app = await openPrices(tester);
      await expectCleanLayout(tester, app, Routes.adminPrices, 'Save settings');
      expect(find.byKey(const ValueKey('prices.readOnly')), findsOneWidget);
    });

    testWidgets('settings with every error', (tester) async {
      final app = await openPrices(tester);
      await enterKey(tester, 'settings.grace', '999');
      await enterKey(tester, 'settings.idleLock', '0');
      await enterKey(tester, 'settings.lodgingName', '');
      await tapKey(tester, 'settings.save');
      await expectCleanLayout(
        tester,
        app,
        Routes.adminPrices,
        'Enter the lodging name.',
      );
    });

    testWidgets("the owner's Prices: edits, errors and the add row", (
      tester,
    ) async {
      final app = await openPrices(tester, asOwner: true);
      await enterKey(tester, 'price.${SeedIds.deluxe}', '750');
      await enterKey(tester, 'price.${SeedIds.vip}', '250000');
      await tapKey(tester, 'prices.save');
      await tapKey(tester, 'categories.add');
      await expectCleanLayout(
        tester,
        app,
        Routes.adminPrices,
        'The price can be at most KES 100,000.',
      );
      expect(find.byKey(const ValueKey('settings.save')), findsNothing);
    });

    group('with the Backups card', () {
      late Directory temp;
      setUp(() {
        temp = Directory.systemTemp.createTempSync('lodging_layout');
        env.backupFolder = temp.path;
        env.clock.set(nairobiInstant(2026, 10, 20, 9));
      });
      tearDown(() => temp.deleteSync(recursive: true));

      /// A long second-folder path that isn't there (the USB drive out).
      Future<void> unpluggedSecondFolder(UserAccount supervisor) async {
        await BackupService(
          env.db,
          env.audit,
          env.clock,
          SettingsRepository(env.db),
          folder: temp.path,
        ).setSecondFolder(
          supervisor,
          r'E:\Sunrise Lodge backups\Front desk PC\Daily copies 2026',
        );
      }

      testWidgets('a backup with its second copy skipped', (tester) async {
        final app = await openPrices(tester, before: unpluggedSecondFolder);
        await settleRealIo(
          tester,
          () => app.read(backupsProvider).second is SecondSkipped,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('backups.second.note')),
        );
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'Second copy skipped: USB drive not found. Main backup OK.',
        );
      });

      testWidgets('a failed backup: the sidebar chip and the reason', (
        tester,
      ) async {
        Directory(
          '${temp.path}${Platform.pathSeparator}'
          '${backupFileName(env.clock.now())}.partial',
        ).createSync();
        final app = await openPrices(tester, before: unpluggedSecondFolder);
        await settleRealIo(
          tester,
          () => app.read(backupsProvider).lastFailure != null,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('backups.failed')),
        );
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'Backup failed · none yet',
        );
      });
    });

    testWidgets('the confirmation dialog', (tester) async {
      final app = await openPrices(tester, asOwner: true);
      for (final id in [SeedIds.vip, SeedIds.deluxe, SeedIds.comfort]) {
        await enterKey(tester, 'price.$id', '12500');
      }
      await tapKey(tester, 'prices.save');
      await expectCleanLayout(tester, app, Routes.adminPrices, 'Confirm');
    });

    group('price requests', () {
      late String deluxeRequest;

      /// Waiting (Deluxe, a long reason), stale (VIP: the owner changed it
      /// since), rejected (Comfort, a long reason), and one ended by
      /// closing Dormitory.
      Future<void> fourRequests(UserAccount supervisor) async {
        final owner = env.owner!;
        final requests = PriceRequestsRepository(env.db, env.audit);
        final prices = PricesRepository(env.db, env.audit);
        deluxeRequest = await requests.request(
          supervisor,
          categoryId: SeedIds.deluxe,
          newPrice: 750,
          reason:
              'Other lodgings nearby charge 800 for the same room, and '
              'ours were repainted last month',
        );
        await requests.request(
          supervisor,
          categoryId: SeedIds.vip,
          newPrice: 1250,
          reason: 'New mattresses',
        );
        await prices.savePrices(owner, {SeedIds.vip: 1100});
        final comfort = await requests.request(
          supervisor,
          categoryId: SeedIds.comfort,
          newPrice: 650,
        );
        await requests.decide(
          owner,
          comfort,
          approve: false,
          note:
              'Keep Comfort where it is until the second floor is '
              'finished; we will look at it again in December',
        );
        final dormitory = (await prices.categories())
            .firstWhere((u) => u.category.name == 'Dormitory')
            .category
            .id;
        await requests.request(
          supervisor,
          categoryId: dormitory,
          newPrice: 350,
        );
        await prices.closeCategory(owner, dormitory);
      }

      testWidgets("the supervisor's requests, chips, and the request "
          'dialog with its error', (tester) async {
        final app = await openPrices(tester, before: fourRequests);
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'WAITING · KES 750',
        );
        expect(find.textContaining('Withdrawn · category closed'), findsOne);
        await tapKey(tester, 'categories.request.${SeedIds.normal}');
        await enterKey(
          tester,
          'priceRequest.reason',
          'Every other lodging on this street raised Normal beds in '
              'September',
        );
        await tapKey(tester, 'priceRequest.send');
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'Enter a price.',
        );
      });

      testWidgets("the owner's request cards, one stale, and the reject "
          'dialog with its error', (tester) async {
        final app = await openPrices(
          tester,
          before: fourRequests,
          asOwner: true,
        );
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'Request from Grace (supervisor)',
        );
        expect(
          find.textContaining('VIP is now KES 1,100, not 1,000.'),
          findsOne,
        );
        await tapKey(tester, 'priceRequest.reject.$deluxeRequest');
        await tapKey(tester, 'priceReject.reject');
        await expectCleanLayout(
          tester,
          app,
          Routes.adminPrices,
          'Give a reason for rejecting the price change.',
        );
      });

      testWidgets("the owner's Today with price rows", (tester) async {
        await withOwner();
        final supervisor = (await env.users.findByUsername('supervisor'))!
            .account;
        final requests = PriceRequestsRepository(env.db, env.audit);
        for (final (category, price) in [
          (SeedIds.deluxe, 750),
          (SeedIds.vip, 1250),
          (SeedIds.normal, 450),
        ]) {
          await requests.request(
            supervisor,
            categoryId: category,
            newPrice: price,
          );
        }
        final app = await pumpDeskApp(tester, env, size: size);
        await signInAs(tester, 'owner', 'owner-pass');
        await expectCleanLayout(tester, app, Routes.today, 'Deluxe: 700 → 750');
        expect(find.text('−50'), findsOne);
      });
    });
  });

  group('Cloud sync (sync-1)', () {
    testWidgets("the owner's Connect form with every error", (tester) async {
      await withOwner();
      env.cloud = FakeCloud(serverNow: () => env.clock.now());
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await tapKey(tester, 'shell.syncPill');
      await tapKey(tester, 'sync.connect');
      await expectCleanLayout(
        tester,
        app,
        Routes.today,
        'Enter the install code.',
      );
    });

    testWidgets('a PC clock 12 minutes slow: the pill and the panel', (
      tester,
    ) async {
      await withOwner();
      final cloud = env.cloud = FakeCloud(
        serverNow: () => env.clock.now().add(const Duration(minutes: 12)),
      );
      final engine = SyncEngine(
        db: env.db,
        audit: env.audit,
        cloud: cloud,
        secrets: env.deskSecrets,
        clock: env.clock,
      );
      await engine.start();
      await engine.connect(
        owner: env.owner!,
        installCode: 'ABCD-EFGH-JKLM',
        ownerEmail: testOwnerEmail,
        password: testOwner.password,
      );
      await engine.ownerLeft();
      cloud.dropDeskSession();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await expectCleanLayout(tester, app, Routes.home, 'PC clock 12 min slow');
      await tapKey(tester, 'shell.syncPill');
      await expectCleanLayout(tester, app, Routes.home, 'Check the PC’s clock');
    });

    testWidgets('a desk that needs reconnecting, as the owner sees it', (
      tester,
    ) async {
      await withOwner();
      final cloud = env.cloud = FakeCloud(serverNow: () => env.clock.now());
      final engine = SyncEngine(
        db: env.db,
        audit: env.audit,
        cloud: cloud,
        secrets: env.deskSecrets,
        clock: env.clock,
      );
      await engine.start();
      await engine.connect(
        owner: env.owner!,
        installCode: 'ABCD-EFGH-JKLM',
        ownerEmail: 'amina.wanjiru.owner@example.com',
        password: 'owner-pass',
      );
      await engine.ownerLeft();
      cloud.dropDeskSession();
      env.deskSecrets.credentials = null;
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await tapKey(tester, 'shell.syncPill');
      await expectCleanLayout(
        tester,
        app,
        Routes.today,
        'This desk needs reconnecting.',
      );
    });
  });

  group('The owner (sign-in, Today, Staff)', () {
    testWidgets("the one-time owner's account screen", (tester) async {
      await env.audit.writeWithAudit(
        action: 'user.create',
        userId: null,
        body: (w) => w.insert(
          env.db.users,
          UsersCompanion.insert(
            fullName: 'Grace Supervisor',
            username: 'supervisor',
            passwordHash: 'x',
            role: Role.supervisor.name,
            mustChangePassword: false,
          ),
        ),
      );
      final app = await pumpDeskApp(tester, env, size: size);
      await tapKey(tester, 'setup.submit'); // every error
      await expectCleanLayout(
        tester,
        app,
        Routes.setup,
        "Create the owner's account",
      );
    });

    testWidgets('Today, a new lodging: nothing yet', (tester) async {
      await withOwner();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await expectCleanLayout(tester, app, Routes.today, 'Collected today');
      expect(
        find.byKey(const ValueKey('today.attention.empty')),
        findsOneWidget,
      );
    });

    testWidgets('Today, busy: 12 rooms, six refunds waiting, long names', (
      tester,
    ) async {
      env.clock.set(nairobiInstant(2026, 10, 20, 19));
      final supervisor = await env.createFirstSupervisor(testSetup);
      final repo = RoomsRepository(env.db, env.audit);
      final early = <String>[];
      for (var n = 1; n <= 12; n++) {
        final room = await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.vip,
            bedBCategoryId: SeedIds.comfort,
          ),
        );
        final stay = await env.checkIn(
          room.beds.first.id,
          by: supervisor,
          nights: 30,
        );
        if (n <= 6) early.add(stay);
      }
      env.clock.set(nairobiInstant(2026, 10, 21, 14));
      for (final stay in early) {
        await env.checkOut(stay, by: supervisor);
      }
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await expectCleanLayout(tester, app, Routes.today, 'Refund to approve');
      expect(find.text('And 2 more.'), findsOneWidget);
    });

    testWidgets("the owner's Staff with an error", (tester) async {
      await withOwner();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await tapNav(tester, Routes.adminStaff);
      await tapKey(tester, 'addUser.save');
      await expectCleanLayout(tester, app, Routes.adminStaff, 'Add supervisor');
    });
  });

  group('Refunds (AD-7)', () {
    late UserAccount desk;
    late RefundsRepository refunds;

    /// Three early checkouts with long names: one waiting, one approved,
    /// one rejected. Returns the refund ids in that order.
    Future<List<String>> threeRefunds() async {
      env.clock.set(nairobiInstant(2026, 10, 15, 19));
      final supervisor = await env.createFirstSupervisor(testSetup);
      desk = await env.addReceptionist('desk');
      refunds = RefundsRepository(env.db, env.audit);
      final ids = <String>[];
      for (final n in ['5', '6', '7']) {
        final room = await RoomsRepository(env.db, env.audit).createRoom(
          supervisor,
          NewRoom(
            number: n,
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.vip,
            bedBCategoryId: null,
          ),
        );
        env.clock.set(nairobiInstant(2026, 10, 15, 19));
        final stay = await env.checkIn(
          room.beds.single.id,
          by: desk,
          nights: 20,
        );
        env.clock.set(nairobiInstant(2026, 10, 16, 10, 30));
        await env.checkOut(stay, by: desk);
      }
      for (final r in await env.db.select(env.db.refunds).get()) {
        ids.add(r.id);
      }
      await refunds.decide(env.owner!, ids[1], approve: true);
      await refunds.decide(
        env.owner!,
        ids[2],
        approve: false,
        note:
            'The guest agreed to keep the nights for next month instead '
            'of a refund',
      );
      env.clock.set(nairobiInstant(2026, 10, 16, 12));
      return ids;
    }

    testWidgets("the owner's refund detail and the reject dialog", (
      tester,
    ) async {
      final ids = await threeRefunds();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'owner', 'owner-pass');
      await tapKey(tester, 'today.attention.refund.${ids[0]}');
      await expectCleanLayout(
        tester,
        app,
        Routes.refundDetail,
        'Refund request',
      );
      await tapKey(tester, 'refund.reject');
      await tapKey(tester, 'refund.reason.reject'); // the reason's error
      await expectCleanLayout(
        tester,
        app,
        Routes.refundDetail,
        'Reject this refund?',
      );
    });

    testWidgets('the desk: to pay, waiting and rejected', (tester) async {
      await threeRefunds();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'desk', 'desk-pass');
      await tapKey(tester, 'shift.continue');
      await tapNav(tester, Routes.refunds);
      await expectCleanLayout(tester, app, Routes.refunds, 'To pay · 1');
      expect(find.text('Waiting for owner approval · 1'), findsOneWidget);
    });

    testWidgets('the pay panel with every error, then the REFUND receipt', (
      tester,
    ) async {
      final ids = await threeRefunds();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'desk', 'desk-pass');
      await tapKey(tester, 'shift.continue');
      await tapNav(tester, Routes.refunds);
      await tapKey(tester, 'refunds.pay.${ids[1]}');
      await tapKeyIn(tester, 'pay.method', 'choice.PaymentMethod.paybill');
      await enterKey(tester, 'pay.sendTo', '0722');
      await tapKey(tester, 'pay.save');
      await expectCleanLayout(
        tester,
        app,
        Routes.refunds,
        'Enter the M-Pesa code.',
      );
      await enterKey(tester, 'pay.sendTo', '0711000482');
      await enterKey(tester, 'pay.mpesaCode', 'QJK7H2LM4P');
      await tapKey(tester, 'pay.save');
      await expectCleanLayout(tester, app, Routes.refunds, 'Refund paid');
      expect(find.text('REFUND'), findsWidgets);
    });
  });

  group('Users & staff (AD-4)', () {
    Future<(ProviderContainer, String)> openStaff(WidgetTester tester) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final staff = StaffRepository(env.db, env.audit, env.hasher);
      final mary = await env.addReceptionist('mary');
      await env.openShift(mary, startingCash: 500);
      await env.addReceptionist('james', mustChangePassword: true);
      final kevin = await env.addReceptionist('kevin');
      await staff.disableUser(supervisor, kevin.id);
      final rose = await staff.addHousekeeper(
        supervisor,
        name: 'Rose Akinyi Wanjiru',
        phone: '0722123310',
      );
      await staff.addHousekeeper(supervisor, name: 'John Mutua', phone: '');
      final old = await staff.addHousekeeper(
        supervisor,
        name: 'Esther Njeri',
        phone: '0110234567',
      );
      await staff.deactivateHousekeeper(supervisor, old.id);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.adminStaff);
      return (app, rose.id);
    }

    testWidgets('users and housekeepers', (tester) async {
      final (app, _) = await openStaff(tester);
      await expectCleanLayout(
        tester,
        app,
        Routes.adminStaff,
        'Add receptionist',
      );
    });

    testWidgets('form errors and a housekeeper being edited', (tester) async {
      final (app, roseId) = await openStaff(tester);
      await enterKey(tester, 'addUser.username', 'x');
      await enterKey(tester, 'addUser.password', 'short');
      await tapKey(tester, 'addUser.save');
      await tapKey(tester, 'hk.edit.$roseId');
      await enterKey(tester, 'hk.editPhone', '123');
      await tapKey(tester, 'hk.save');
      await expectCleanLayout(tester, app, Routes.adminStaff, 'Deactivate');
    });

    testWidgets('the disable warning dialog', (tester) async {
      final (app, _) = await openStaff(tester);
      await tapKey(tester, 'users.disable.mary');
      await expectCleanLayout(
        tester,
        app,
        Routes.adminStaff,
        'Disable Desk MARY?',
      );
    });
  });

  group('Guests (FD-3)', () {
    Future<ProviderContainer> openGuests(WidgetTester tester) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final guests = GuestsRepository(env.db, env.audit);
      for (var i = 0; i < 9; i++) {
        await guests.register(
          supervisor,
          GuestForm(
            fullName: 'Guest With A Rather Long Full Name $i',
            phone: '07224189${i.toString().padLeft(2, '0')}',
            idType: i.isEven ? IdType.passport : IdType.nationalId,
            idNumber: i.isEven ? 'AK12345$i' : '1234567$i',
          ),
        );
      }
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.guests);
      return app;
    }

    testWidgets('empty search', (tester) async {
      final app = await openGuests(tester);
      await expectCleanLayout(
        tester,
        app,
        Routes.guests,
        'Find by phone or ID number',
      );
    });

    testWidgets('8 matches, one opened, correcting with errors', (
      tester,
    ) async {
      final app = await openGuests(tester);
      await enterKey(tester, 'guests.search', '0722');
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Long Full Name 1').first);
      await tester.pumpAndSettle();
      await tapKey(tester, 'correct.open');
      await enterKey(tester, 'correct.phone', '12');
      await enterKey(tester, 'correct.idNumber', 'x');
      await tapKey(tester, 'correct.save');
      await expectCleanLayout(tester, app, Routes.guests, 'Save changes');
    });

    testWidgets('registering with errors and a shared-phone notice', (
      tester,
    ) async {
      final app = await openGuests(tester);
      await tapKey(tester, 'guests.register');
      await enterKey(tester, 'newGuest.phone', '0722418900');
      await enterKey(tester, 'newGuest.idNumber', '123');
      await tapKey(tester, 'newGuest.save');
      await expectCleanLayout(tester, app, Routes.guests, 'Register guest');
    });
  });

  group('Bed board (FD-2)', () {
    /// 12 rooms as on the artboard: 6 with one bed, 6 with two (18 beds),
    /// some in use, some to clean; with [overstay], Room 5 B overstays.
    Future<ProviderContainer> openBoard(
      WidgetTester tester, {
      required bool overstay,
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final repo = RoomsRepository(env.db, env.audit);
      final created = <String, RoomSummary>{};
      for (var n = 1; n <= 12; n++) {
        final twoBeds = const {2, 3, 5, 7, 8, 11}.contains(n);
        created['$n'] = await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: null,
            notes: null,
            bedACategoryId: n.isEven ? SeedIds.deluxe : SeedIds.comfort,
            bedBCategoryId: twoBeds ? SeedIds.normal : null,
          ),
        );
      }
      if (overstay) {
        // Yesterday's 1-night stay: paid to 10:00 today, long past grace.
        env.clock.set(env.clock.now().subtract(const Duration(days: 2)));
        await env.checkIn(created['5']!.beds.last.id, by: supervisor);
        env.clock.set(env.clock.now().add(const Duration(days: 2)));
      }
      for (final n in ['2', '3', '6', '8', '9']) {
        await env.checkIn(created[n]!.beds.first.id, by: supervisor, nights: 3);
      }
      final gone = await env.checkIn(
        created['4']!.beds.first.id,
        by: supervisor,
      );
      await env.checkOut(gone, by: supervisor);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      return app;
    }

    double gridOverflow(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('board.grid')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .maxScrollExtent;

    testWidgets('12 rooms, no overstay: everything fits without scrolling', (
      tester,
    ) async {
      final app = await openBoard(tester, overstay: false);
      await expectCleanLayout(tester, app, Routes.home, 'New check-in');
      expect(find.byKey(const ValueKey('board.overstayBar')), findsNothing);
      if (size == deskSize) {
        expect(find.byKey(const ValueKey('board.room.12')), findsOneWidget);
      }
      // At the laptop's width the whole board fits, as on the artboard.
      if (size == deskSize) expect(gridOverflow(tester), 0);
    });

    testWidgets('12 rooms with the overstay bar: no overflow', (tester) async {
      final app = await openBoard(tester, overstay: true);
      await expectCleanLayout(tester, app, Routes.home, 'New check-in');
      expect(find.byKey(const ValueKey('board.overstayBar')), findsOneWidget);
    });

    // A busy day as on the lodging's own PC (25 Nov): 26 overstays and 26
    // beds to clean. The Now strip stays a summary, the grid's first row is
    // on the first screen, and no top bar text is cut, at Windows text
    // scaling too.
    for (final scale in const [1.0, 1.25, 1.5]) {
      testWidgets('a busy day, text ×$scale: the grid starts on the first '
          'screen; nothing in the top bar is cut', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await withOwner();
        final supervisor = (await env.users.findByUsername('supervisor'))!
            .account;
        final repo = RoomsRepository(env.db, env.audit);
        final rooms = <RoomSummary>[];
        for (var n = 1; n <= 56; n++) {
          rooms.add(
            await repo.createRoom(
              supervisor,
              NewRoom(
                number: 'A$n',
                floor: null,
                notes: null,
                bedACategoryId: SeedIds.deluxe,
                bedBCategoryId: null,
              ),
            ),
          );
        }
        final today = env.clock.now();
        env.clock.set(today.subtract(const Duration(days: 3)));
        for (final r in rooms.take(26)) {
          await env.checkIn(r.beds.single.id, by: supervisor);
        }
        env.clock.set(today);
        for (final r in rooms.skip(26).take(26)) {
          final stay = await env.checkIn(r.beds.single.id, by: supervisor);
          await env.checkOut(stay, by: supervisor);
        }
        final app = await pumpDeskApp(tester, env, size: size);
        await signInAs(tester, 'supervisor', 'super-pass');
        await expectCleanLayout(tester, app, Routes.home, 'New check-in');

        expect(
          find.byKey(const ValueKey('board.overstay.more')),
          findsOneWidget,
        );
        expect(find.textContaining('more · Show all'), findsNothing);
        expect(
          find.byKey(const ValueKey('board.toClean.more')),
          findsOneWidget,
        );
        final first = tester.getRect(
          find.byKey(const ValueKey('board.room.A1')),
        );
        expect(first.bottom, lessThanOrEqualTo(size.height), reason: '$first');

        final bar = find.byKey(const ValueKey('shell.topBar'));
        for (final p in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: bar, matching: find.byType(RichText)),
        )) {
          final text = p.text.toPlainText();
          expect(p.didExceedMaxLines, isFalse, reason: text);
          expect(
            p.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(p.size.width + 0.01),
            reason: '"$text" is cut',
          );
        }
      });
    }
  });

  group('Check-in (FD-4)', () {
    /// The supervisor with a shift of their own, room 7 (A Deluxe, B Comfort)
    /// and a returning guest with a long name.
    Future<ProviderContainer> openCheckIn(
      WidgetTester tester, {
      bool shift = true,
      bool dirtyB = false,
      int extraRooms = 0,
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final repo = RoomsRepository(env.db, env.audit);
      if (shift) {
        await env.openShift(supervisor, startingCash: 0);
      }
      final r7 = await repo.createRoom(
        supervisor,
        const NewRoom(
          number: '7',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      for (var n = 10; n < 10 + extraRooms; n++) {
        await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.deluxe,
            bedBCategoryId: SeedIds.normal,
          ),
        );
      }
      if (dirtyB) {
        // Straight to not_cleaned, so no shift is opened on the way.
        await env.audit.writeWithAudit(
          action: 'bed.update',
          userId: supervisor.id,
          body: (w) => w.update(
            env.db.beds,
            r7.beds.last.id,
            const BedsCompanion(cleanliness: Value('not_cleaned')),
          ),
        );
      }
      await GuestsRepository(env.db, env.audit).register(
        supervisor,
        const GuestForm(
          fullName: 'Grace Wanjiru Achieng-Odhiambo',
          phone: '0722418905',
          idType: IdType.nationalId,
          idNumber: '12343921',
        ),
      );
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      return app;
    }

    Future<void> chooseGuest(WidgetTester tester) async {
      await enterKey(tester, 'checkIn.guestSearch', '0722');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grace Wanjiru Achieng-Odhiambo').first);
      await tester.pumpAndSettle();
    }

    testWidgets('one bed, returning guest, M-Pesa with a code error', (
      tester,
    ) async {
      final app = await openCheckIn(tester);
      await tapKey(tester, 'board.bed.7A');
      await chooseGuest(tester);
      await tapKey(tester, 'choice.PaymentMethod.paybill');
      await tapKey(tester, 'checkIn.save'); // no code yet
      await expectCleanLayout(tester, app, Routes.checkIn, 'New check-in');
      expect(find.text('Enter the M-Pesa code.'), findsOneWidget);
    });

    testWidgets('both beds, a new guest sharing a phone, with errors', (
      tester,
    ) async {
      final app = await openCheckIn(tester);
      await tapKey(tester, 'board.bed.7A');
      await tapKey(tester, 'checkIn.wholeRoom');
      await enterKey(tester, 'checkIn.guestSearch', '0722 418 905');
      await tester.pumpAndSettle();
      await tapKey(tester, 'checkIn.newGuestWithPhone');
      await enterKey(tester, 'checkIn.newGuest.fullName', 'Tom Achieng');
      await enterKey(tester, 'checkIn.newGuest.idNumber', '12');
      await tester.pumpAndSettle();
      await tapKey(tester, 'choice.PaymentMethod.cash');
      await tapKey(tester, 'checkIn.save');
      await expectCleanLayout(tester, app, Routes.checkIn, 'New check-in');
      expect(find.byKey(const ValueKey('checkIn.sharedPhone')), findsOneWidget);
      expect(find.text('Choose the ID type.'), findsOneWidget);
      expect(find.text('7 A · 1 night × KES 700'), findsOneWidget);
    });

    testWidgets('no match: the new guest form, and a registered ID', (
      tester,
    ) async {
      final app = await openCheckIn(tester);
      await tapKey(tester, 'board.bed.7A');
      await enterKey(tester, 'checkIn.guestSearch', '0733 120 455');
      await tester.pumpAndSettle();
      await enterKey(tester, 'checkIn.newGuest.fullName', 'Tom Otieno');
      await tapKey(tester, 'checkIn.idType.national_id');
      await enterKey(tester, 'checkIn.newGuest.idNumber', '12343921');
      await tester.pumpAndSettle();
      await tapKey(tester, 'choice.PaymentMethod.paybill');
      await enterKey(tester, 'checkIn.mpesaCode', 'QKF7H2LX9P');
      await tester.pumpAndSettle();
      await tapKey(tester, 'checkIn.save');
      await expectCleanLayout(tester, app, Routes.checkIn, 'New check-in');
      expect(find.byKey(const ValueKey('checkIn.idTaken')), findsOneWidget);
    });

    testWidgets('Bed B needs cleaning: the whole room says why', (
      tester,
    ) async {
      final app = await openCheckIn(tester, dirtyB: true);
      await tapKey(tester, 'board.bed.7A');
      await chooseGuest(tester);
      await expectCleanLayout(tester, app, Routes.checkIn, 'New check-in');
      expect(find.text('· 7 B needs cleaning first'), findsOneWidget);
    });

    testWidgets('no shift of their own', (tester) async {
      final app = await openCheckIn(tester, shift: false);
      await tapKey(tester, 'board.bed.7A');
      await expectCleanLayout(
        tester,
        app,
        Routes.checkIn,
        'Open your shift first',
      );
    });

    testWidgets('choosing from 25 Ready beds', (tester) async {
      final app = await openCheckIn(tester, extraRooms: 12);
      await tapKey(tester, 'board.newCheckIn');
      await tapKey(tester, 'checkIn.changeBed');
      await expectCleanLayout(tester, app, Routes.checkIn, 'Ready beds · 26');
      expect(find.byKey(const ValueKey('checkIn.pick.7A')), findsOneWidget);
    });

    testWidgets('after saving: checked in', (tester) async {
      final app = await openCheckIn(tester);
      await tapKey(tester, 'board.bed.7A');
      await tapKey(tester, 'checkIn.wholeRoom');
      await chooseGuest(tester);
      await tapKey(tester, 'choice.PaymentMethod.cash');
      await tapKey(tester, 'checkIn.save');
      await expectCleanLayout(tester, app, Routes.checkIn, 'Checked in');
    });
  });

  group('Receipts (FD-6)', () {
    testWidgets('a list of receipts and a two-bed receipt, saved', (
      tester,
    ) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      await env.openShift(supervisor, startingCash: 0);
      final repo = RoomsRepository(env.db, env.audit);
      for (var n = 1; n <= 12; n++) {
        final room = await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.deluxe,
            bedBCategoryId: SeedIds.comfort,
          ),
        );
        await env.checkIn(room.beds.first.id, by: supervisor, nights: n);
      }
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.receipts);
      await tapKey(tester, 'receipts.item.R-000012');
      await tapKey(tester, 'receipt.save');
      // No page title since v2 PR 8a: the open receipt is the check.
      await expectCleanLayout(tester, app, Routes.receipts, 'Save PDF');
      expect(find.byKey(const ValueKey('receipt.saved')), findsOneWidget);
    });

    /// 34 receipts (two pages), a long guest name, one voided.
    Future<ProviderContainer> busyReceipts(
      WidgetTester tester, {
      String user = 'supervisor',
      String password = 'super-pass',
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final mary = await env.addReceptionist('mary');
      await env.openShift(mary, startingCash: 0);
      final repo = RoomsRepository(env.db, env.audit);
      String? first;
      for (var n = 1; n <= 17; n++) {
        final room = await repo.createRoom(
          supervisor,
          NewRoom(
            number: '$n',
            floor: null,
            notes: null,
            bedACategoryId: SeedIds.deluxe,
            bedBCategoryId: SeedIds.comfort,
          ),
        );
        for (final bed in room.beds) {
          env.clock.advance(const Duration(minutes: 1));
          await env.checkIn(bed.id, by: mary);
        }
        first ??= (await env.db.select(env.db.payments).get()).first.id;
      }
      await VoidsRepository(
        env.db,
        env.audit,
      ).voidPayment(supervisor, first!, 'Duplicate');
      // A paid refund: its row wears the Refund tag (v2 PR 8b).
      final room = await repo.createRoom(
        supervisor,
        const NewRoom(
          number: '18',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: null,
        ),
      );
      env.clock.advance(const Duration(minutes: 1));
      final stay = await env.checkIn(room.beds.single.id, by: mary, nights: 3);
      await env.checkOut(stay, by: mary);
      final refunds = RefundsRepository(env.db, env.audit);
      final refund = (await env.db.select(env.db.refunds).get()).single;
      await refunds.decide(env.owner!, refund.id, approve: true);
      await refunds.pay(
        mary,
        PayoutRequest(refundId: refund.id, method: PaymentMethod.cash),
      );
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, user, password);
      await tapNav(tester, Routes.receipts);
      return app;
    }

    Future<void> atScales(
      WidgetTester tester,
      ProviderContainer app,
      String visibleText,
    ) async {
      await expectCleanLayout(tester, app, Routes.receipts, visibleText);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pumpAndSettle();
      await expectCleanLayout(tester, app, Routes.receipts, visibleText);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
    }

    testWidgets('the table (v2 PR 8a), two pages, a voided row, a refund '
        'row; text ×1 and ×1.5', (tester) async {
      final app = await busyReceipts(tester);
      await atScales(tester, app, 'Refund');
      await atScales(tester, app, 'Show older');
      await tapKey(tester, 'receipts.showOlder');
      await atScales(tester, app, 'Void');
    });

    testWidgets('a receipt in the side panel, text ×1 and ×1.5', (
      tester,
    ) async {
      final app = await busyReceipts(tester);
      await tapKey(tester, 'receipts.item.R-000034');
      await atScales(tester, app, 'Save PDF');
    });

    testWidgets('the owner’s table and panel: no Print, text ×1 and ×1.5', (
      tester,
    ) async {
      final app = await busyReceipts(
        tester,
        user: 'owner',
        password: 'owner-pass',
      );
      await atScales(tester, app, 'Show older');
      await tapKey(tester, 'receipts.item.R-000034');
      await atScales(tester, app, 'R-000034');
    });

    testWidgets('Void… (v2 PR 8b): the choice, the reason with its error, '
        'then the voided receipt; text ×1 and ×1.5', (tester) async {
      final app = await busyReceipts(tester);
      await tapKey(tester, 'receipts.item.R-000034');
      await atScales(tester, app, 'Void…');
      await tapKey(tester, 'receipt.voidOpen');
      await atScales(tester, app, 'The whole stay');
      await tapKey(tester, 'void.option.payment');
      await tapKey(tester, 'void.confirm');
      await atScales(tester, app, 'Say why it is being voided.');
      await enterKey(tester, 'void.reason', 'Was M-Pesa, not cash');
      await tapKey(tester, 'void.confirm');
      await atScales(tester, app, 'VOID');
    });

    testWidgets('the bed panel’s receipt, opened from its row (v2 PR 8b)', (
      tester,
    ) async {
      final app = await busyReceipts(tester);
      await tapNav(tester, Routes.home);
      await tapKey(tester, 'board.bed.1A');
      final row = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('panel.receipt.'),
      );
      await tester.tap(row.first);
      await tester.pumpAndSettle();
      await expectCleanLayout(tester, app, Routes.home, 'Back to the bed');
    });

    testWidgets('no receipt matches a search', (tester) async {
      final app = await busyReceipts(tester);
      await enterKey(tester, 'receipts.search', 'R-999');
      await tester.pumpAndSettle();
      await atScales(
        tester,
        app,
        'No receipt matches. Search by receipt number or phone.',
      );
    });
  });

  group('Bed panel (FD-7, FD-8)', () {
    /// The supervisor with a shift, room 5 let for [nights] from Thu 19:00, the
    /// clock then set to [now]; the panel open.
    Future<ProviderContainer> openPanel(
      WidgetTester tester, {
      required int nights,
      required DateTime now,
      bool viaBar = false,
      bool viaExtend = false,
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      env.clock.set(nairobiInstant(2026, 10, 15, 19));
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '5',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      await env.checkIn(room.beds.first.id, by: supervisor, nights: nights);
      env.clock.set(now);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapKey(
        tester,
        viaExtend
            ? 'board.overstay.5A'
            : viaBar
            ? 'board.overstay.5A'
            : 'board.bed.5A',
      );
      return app;
    }

    testWidgets('early checkout with the refund figures', (tester) async {
      final app = await openPanel(
        tester,
        nights: 10,
        now: nairobiInstant(2026, 10, 21, 15),
      );
      await tapKey(tester, 'panel.toCheckOut');
      await expectCleanLayout(tester, app, Routes.home, '5 A');
      expect(find.byKey(const ValueKey('panel.refund')), findsOneWidget);
    });

    testWidgets('late, from the overstay bar, with M-Pesa and an error', (
      tester,
    ) async {
      final app = await openPanel(
        tester,
        nights: 1,
        now: nairobiInstant(2026, 10, 17, 13),
        viaBar: true,
      );
      await tapKeyIn(tester, 'extend.method', 'choice.PaymentMethod.paybill');
      await tapKey(tester, 'panel.checkOut');
      await expectCleanLayout(tester, app, Routes.home, '5 A');
      expect(find.text('Enter the M-Pesa code.'), findsOneWidget);
      expect(find.byKey(const ValueKey('panel.overstay')), findsOneWidget);
    });

    testWidgets('after a late checkout: the receipt in the panel', (
      tester,
    ) async {
      final app = await openPanel(
        tester,
        nights: 1,
        now: nairobiInstant(2026, 10, 16, 11, 30),
      );
      await tapKeyIn(tester, 'extend.method', 'choice.PaymentMethod.cash');
      await tapKey(tester, 'panel.checkOut');
      await expectCleanLayout(tester, app, Routes.home, 'Late checkout');
      expect(find.byKey(const ValueKey('receipt.view')), findsOneWidget);
    });

    testWidgets('extend during an overstay: the minimum, its reason and a '
        'nights error (FD-7)', (tester) async {
      final app = await openPanel(
        tester,
        nights: 1,
        now: nairobiInstant(2026, 10, 18, 12),
        viaExtend: true,
      );
      await enterKey(tester, 'stepper.value', '1');
      await tester.pumpAndSettle();
      await tapKeyIn(tester, 'extend.method', 'choice.PaymentMethod.paybill');
      await expectCleanLayout(tester, app, Routes.home, '5 A');
      expect(find.byKey(const ValueKey('extend.minReason')), findsOneWidget);
      expect(find.byKey(const ValueKey('extend.nightsError')), findsOneWidget);
    });

    testWidgets('after an extension: the receipt in the panel (FD-7)', (
      tester,
    ) async {
      final app = await openPanel(
        tester,
        nights: 1,
        now: nairobiInstant(2026, 10, 16, 8),
      );
      await tapKey(tester, 'panel.extend');
      await tapKey(tester, 'stepper.plus');
      await tapKeyIn(tester, 'extend.method', 'choice.PaymentMethod.cash');
      await tapKey(tester, 'extend.save');
      await expectCleanLayout(tester, app, Routes.home, 'Extended by 2 nights');
      expect(find.byKey(const ValueKey('receipt.view')), findsOneWidget);
    });

    testWidgets('void stay: the receipts, the bed after and the reason (v2 '
        'PR 5)', (tester) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final desk = await env.addReceptionist('desk');
      env.clock.set(nairobiInstant(2026, 10, 15, 19));
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '5',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      await env.checkIn(room.beds.first.id, by: desk);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapKey(tester, 'board.bed.5A');
      await tapKey(tester, 'panel.void');
      await enterKey(tester, 'panel.voidReason', 'Checked into the wrong bed');
      await expectCleanLayout(tester, app, Routes.home, '5 A');
      expect(find.byKey(const ValueKey('panel.voidConfirm')), findsOneWidget);
    });
  });

  group('Cleaning panel (FD-9)', () {
    testWidgets('assign, then the assigned state with Reassign open', (
      tester,
    ) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '7',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: SeedIds.comfort,
        ),
      );
      final staff = StaffRepository(env.db, env.audit, env.hasher);
      await staff.addHousekeeper(supervisor, name: 'Rose Akinyi', phone: '');
      await staff.addHousekeeper(supervisor, name: 'Rose Mutua', phone: '');
      final stay = await env.checkIn(room.beds.first.id, by: supervisor);
      await env.checkOut(stay, by: supervisor);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapKey(tester, 'board.bed.7A');
      await tapKey(tester, 'cleaning.housekeeper');
      await tester.tap(find.text('Rose Akinyi').last);
      await tester.pumpAndSettle();
      await tapKey(tester, 'cleaning.assign');
      await tapKey(tester, 'cleaning.reassign');
      await expectCleanLayout(tester, app, Routes.home, '7 A');
      expect(
        find.byKey(const ValueKey('cleaning.reassignSave')),
        findsOneWidget,
      );
    });
  });

  group('Shift close (FD-11)', () {
    Future<(ProviderContainer, String)> withMaryShift(
      WidgetTester tester, {
      required String signIn,
      Future<void> Function(UserAccount supervisor, String shiftId)? before,
    }) async {
      await withOwner();
      final supervisor = (await env.users.findByUsername('supervisor'))!
          .account;
      final mary = await env.addReceptionist('mary');
      final shift = await env.openShift(mary, startingCash: 1000);
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '7',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: null,
        ),
      );
      await env.checkIn(room.beds.single.id, by: mary, nights: 3);
      await before?.call(supervisor, shift.id);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(
        tester,
        signIn,
        signIn == 'supervisor' ? 'super-pass' : 'desk-pass',
      );
      return (app, shift.id);
    }

    testWidgets('the recount, then the reason step with its error', (
      tester,
    ) async {
      final (app, _) = await withMaryShift(tester, signIn: 'mary');
      await tapKey(tester, 'shift.continue');
      await tapUserMenu(tester, 'shell.closeShift');
      await enterKey(tester, 'closeShift.count', '2000');
      await tapKey(tester, 'closeShift.submit');
      await expectCleanLayout(
        tester,
        app,
        Routes.closeShift,
        'Doesn’t match. Count all the cash again. Your first count is kept.',
      );
      await enterKey(tester, 'closeShift.count', '2900');
      await tapKey(tester, 'closeShift.submit');
      await tapKey(tester, 'closeShift.confirm');
      await expectCleanLayout(tester, app, Routes.closeShift, 'Close shift');
      expect(find.text('Say why the count may be different.'), findsOneWidget);
    });

    testWidgets('Cash: a close to review, its History row expanded, and '
        'the shift it closed gone from On shift', (tester) async {
      // Closed before the app runs: a close is several writes and reads.
      final (app, shiftId) = await withMaryShift(
        tester,
        signIn: 'supervisor',
        before: (supervisor, shiftId) => env.closeShiftWith(
          supervisor,
          shiftId,
          firstCount: 2600,
          counted: 2800,
          reason: 'Change for a large note was given from the float twice',
        ),
      );
      await tapNav(tester, Routes.cash);
      await expectCleanLayout(tester, app, Routes.cash, 'To review');
      expect(
        find.byKey(ValueKey('review.card.shift:$shiftId')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cash.noShift')), findsOneWidget);
      await tapKey(tester, 'cash.row.close.$shiftId');
      await expectCleanLayout(tester, app, Routes.cash, 'Closed by');
    });

    testWidgets('Cash: Mary on shift, and every History filter', (
      tester,
    ) async {
      final (app, _) = await withMaryShift(tester, signIn: 'supervisor');
      await tapNav(tester, Routes.cash);
      await expectCleanLayout(tester, app, Routes.cash, 'Close this shift');
      for (final chip in ['closes', 'checks', 'collections', 'needsReview']) {
        await tapKey(tester, 'cash.chip.$chip');
        await expectCleanLayout(tester, app, Routes.cash, 'History');
      }
    });

    testWidgets('Cash before the first count', (tester) async {
      await withOwner();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      await tapNav(tester, Routes.cash);
      await expectCleanLayout(tester, app, Routes.cash, 'Not counted yet');
      // The count itself is a focused flow: "Cash flows (PR 7b)" below.
    });
  });
  group('Cash flows (PR 7b), text ×1 and ×1.5', () {
    /// Clean at text scale 1, then at 1.5 (Windows text scaling), then
    /// back to 1 for the next step.
    Future<void> clean(
      WidgetTester tester,
      ProviderContainer app,
      String route,
      String visibleText,
    ) async {
      await expectCleanLayout(tester, app, route, visibleText);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pumpAndSettle();
      await expectCleanLayout(tester, app, route, visibleText);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
    }

    Future<UserAccount> supervisorAccount() async =>
        (await env.users.findByUsername('supervisor'))!.account;

    /// Mary on shift with KES 2,100 in cash: the drawer should hold 3,100.
    Future<(UserAccount, String)> maryOnShift() async {
      await withOwner();
      final supervisor = await supervisorAccount();
      final mary = await env.addReceptionist('mary');
      final shift = await env.openShift(mary, startingCash: 1000);
      final room = await RoomsRepository(env.db, env.audit).createRoom(
        supervisor,
        const NewRoom(
          number: '7',
          floor: null,
          notes: null,
          bedACategoryId: SeedIds.deluxe,
          bedBCategoryId: null,
        ),
      );
      await env.checkIn(room.beds.single.id, by: mary, nights: 3);
      return (supervisor, shift.id);
    }

    Future<ProviderContainer> asSupervisor(WidgetTester tester) async {
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'supervisor', 'super-pass');
      return app;
    }

    Future<void> pickMary(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('drawer.presentPick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desk MARY').last);
      await tester.pumpAndSettle();
    }

    testWidgets('Count drawer: who is here, count, recount, reason, done', (
      tester,
    ) async {
      await maryOnShift();
      final app = await asSupervisor(tester);
      await tapNav(tester, Routes.cash);
      await tapKey(tester, 'cash.check');
      await clean(tester, app, Routes.drawerCount, 'Confirm Desk is here');
      await tapKey(tester, 'drawer.cosign');
      await clean(
        tester,
        app,
        Routes.drawerCount,
        'That password isn’t right.',
      );
      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
      await clean(tester, app, Routes.drawerCount, 'Submit the count');
      await enterKey(tester, 'drawer.count', '3000');
      await tapKey(tester, 'drawer.submit');
      await clean(tester, app, Routes.drawerCount, 'Submit the recount');
      await enterKey(tester, 'drawer.count', '3050');
      await tapKey(tester, 'drawer.submit');
      await tapKey(tester, 'drawer.reasonSave');
      await clean(
        tester,
        app,
        Routes.drawerCount,
        'Say why the count may be different.',
      );
      await enterKey(tester, 'drawer.reason', 'Change given twice');
      await tapKey(tester, 'drawer.reasonSave');
      await clean(tester, app, Routes.drawerCount, 'Counted');
    });

    testWidgets('Collect cash with no shift open: the picker, taken away '
        'with its error, done with the week’s figures', (tester) async {
      final (supervisor, shiftId) = await maryOnShift();
      await env.closeShiftWith(supervisor, shiftId, firstCount: 3100);
      final app = await asSupervisor(tester);
      await tapNav(tester, Routes.cash);
      await tapKey(tester, 'cash.collect');
      await clean(tester, app, Routes.drawerCount, 'Who is at the desk');
      await pickMary(tester);
      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
      await enterKey(tester, 'drawer.count', '3100');
      await tapKey(tester, 'drawer.submit');
      await enterKey(tester, 'drawer.removed', '9000');
      await tapKey(tester, 'drawer.removedSave');
      await clean(
        tester,
        app,
        Routes.drawerCount,
        'You can’t take away more than you counted.',
      );
      await enterKey(tester, 'drawer.removed', '3000');
      await tapKey(tester, 'drawer.removedSave');
      await tapKey(tester, 'drawer.showWeek');
      await clean(tester, app, Routes.drawerCount, 'Left in the drawer');
    });

    testWidgets('Starting cash: who is here with its help, the count, done; '
        'and refused once counted', (tester) async {
      await withOwner();
      await env.addReceptionist('mary');
      final app = await asSupervisor(tester);
      await tapNav(tester, Routes.cash);
      await tapKey(tester, 'cash.countStart');
      await clean(tester, app, Routes.drawerCount, 'Who is at the desk');
      await pickMary(tester);
      await enterKey(tester, 'drawer.password', 'desk-pass');
      await tapKey(tester, 'drawer.cosign');
      await clean(tester, app, Routes.drawerCount, 'Submit the count');
      await enterKey(tester, 'drawer.count', '2000');
      await tapKey(tester, 'drawer.submit');
      await clean(tester, app, Routes.drawerCount, 'Counted');
      await tapKey(tester, 'drawer.back');
      app.read(routerProvider).go(Routes.drawerCountFor('start'));
      await tester.pumpAndSettle();
      await clean(
        tester,
        app,
        Routes.drawerCount,
        'The starting cash is already counted.',
      );
    });

    testWidgets('Starting cash with no receptionist: straight to the count', (
      tester,
    ) async {
      await withOwner();
      final app = await asSupervisor(tester);
      await tapNav(tester, Routes.cash);
      await tapKey(tester, 'cash.countStart');
      await tapKey(tester, 'drawer.submit');
      await clean(
        tester,
        app,
        Routes.drawerCount,
        'Enter the cash you counted.',
      );
    });

    testWidgets('Close shift: each stage with its errors; done with the '
        'figures', (tester) async {
      final (_, shiftId) = await maryOnShift();
      final app = await asSupervisor(tester);
      app.read(routerProvider).go(Routes.closeShiftFor(shiftId));
      await tester.pumpAndSettle();
      await tapKey(tester, 'closeShift.submit');
      await clean(
        tester,
        app,
        Routes.closeShift,
        'Enter the cash you counted.',
      );
      await enterKey(tester, 'closeShift.count', '3000');
      await tapKey(tester, 'closeShift.submit');
      await clean(tester, app, Routes.closeShift, 'Submit the recount');
      await enterKey(tester, 'closeShift.count', '3050');
      await tapKey(tester, 'closeShift.submit');
      await tapKey(tester, 'closeShift.confirm');
      await clean(
        tester,
        app,
        Routes.closeShift,
        'Say why the count may be different.',
      );
      await enterKey(tester, 'closeShift.reason', 'Change given twice');
      await tapKey(tester, 'closeShift.confirm');
      await clean(tester, app, Routes.closeShift, 'M-Pesa taken');
    });

    testWidgets('Close shift, the receptionist’s count and done step', (
      tester,
    ) async {
      await maryOnShift();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'mary', 'desk-pass');
      await tapKey(tester, 'shift.continue');
      await tapUserMenu(tester, 'shell.closeShift');
      await clean(
        tester,
        app,
        Routes.closeShift,
        'Count all the cash in the drawer.',
      );
      await enterKey(tester, 'closeShift.count', '3100');
      await tapKey(tester, 'closeShift.submit');
      await clean(tester, app, Routes.closeShift, 'Your count is recorded.');
    });

    testWidgets('Open shift, no starting cash: the receptionist', (
      tester,
    ) async {
      await withOwner();
      await env.addReceptionist('mary');
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'mary', 'desk-pass');
      await clean(
        tester,
        app,
        Routes.shift,
        'The starting cash isn’t counted yet. Ask the supervisor.',
      );
    });

    testWidgets('Open shift, no starting cash: the supervisor', (tester) async {
      await withOwner();
      final app = await asSupervisor(tester);
      app.read(routerProvider).go(Routes.shiftThen(Routes.checkIn));
      await tester.pumpAndSettle();
      await clean(tester, app, Routes.shift, 'Count the starting cash first.');
    });

    testWidgets('Open shift: new', (tester) async {
      await withOwner();
      await env.addReceptionist('mary');
      await env.startDrawer(counted: 1000);
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'mary', 'desk-pass');
      await clean(tester, app, Routes.shift, 'Open your shift');
    });

    testWidgets('Open shift: resume', (tester) async {
      await maryOnShift();
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'mary', 'desk-pass');
      await clean(tester, app, Routes.shift, 'Continue my shift');
    });

    testWidgets('Open shift: blocked, the receptionist', (tester) async {
      await maryOnShift();
      await env.addReceptionist('tom');
      final app = await pumpDeskApp(tester, env, size: size);
      await signInAs(tester, 'tom', 'desk-pass');
      await clean(tester, app, Routes.shift, 'Ask Desk or the supervisor.');
    });

    testWidgets('Open shift: blocked, the supervisor', (tester) async {
      await maryOnShift();
      final app = await asSupervisor(tester);
      app.read(routerProvider).go(Routes.shiftThen(Routes.home));
      await tester.pumpAndSettle();
      await clean(tester, app, Routes.shift, 'Close Desk’s shift');
    });
  });
}
