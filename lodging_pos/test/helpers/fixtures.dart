import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/sync/desk_secret_store.dart';
import 'package:lodging_pos/core/sync/sync_providers.dart';
import 'package:lodging_pos/app/app.dart';
import 'package:lodging_pos/app/router.dart';
import 'package:lodging_pos/core/audit/audit_writer.dart';
import 'package:lodging_pos/core/auth/password_hasher.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/clock.dart';
import 'package:lodging_pos/core/clock/clock_time.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/database/database_provider.dart';
import 'package:lodging_pos/features/auth/data/user_repository.dart';
import 'package:lodging_pos/features/auth/domain/setup.dart';
import 'package:lodging_pos/features/auth/presentation/idle_lock.dart';
import 'package:lodging_pos/features/backup/presentation/backup_providers.dart';
import 'package:lodging_pos/features/bed_board/presentation/bed_board_providers.dart';
import 'package:lodging_pos/features/guests/data/guests_repository.dart';
import 'package:lodging_pos/features/receipts/presentation/receipts_providers.dart';
import 'package:lodging_pos/features/guests/domain/guest.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/shifts/data/drawer_repository.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';
import 'package:lodging_pos/features/shifts/domain/shift.dart';
import 'package:lodging_pos/features/stays/data/check_in_repository.dart';
import 'package:lodging_pos/features/stays/data/check_out_repository.dart';
import 'package:lodging_pos/features/stays/data/extend_repository.dart';
import 'package:lodging_pos/features/stays/domain/check_out.dart';
import 'package:lodging_pos/features/stays/domain/check_in.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';

import 'fake_cloud.dart';

/// 22:00 Nairobi, 14 Oct 2026.
final testT0 = DateTime.utc(2026, 10, 14, 19);

/// The owner every test lodging has: made by the real first run.
const testOwner = SetupInput(
  fullName: 'Amina Owner',
  username: 'Owner',
  password: 'owner-pass',
  confirmPassword: 'owner-pass',
  lodgingName: 'Sunrise Lodge',
);

/// The supervisor the tests mostly sign in as.
const testSetup = SetupInput(
  fullName: 'Grace Supervisor',
  username: 'Supervisor',
  password: 'super-pass',
  confirmPassword: 'super-pass',
  lodgingName: 'Sunrise Lodge',
);

/// An in-memory database (or [executor], e.g. a real file) with the real
/// writer and a fast hasher.
class TestEnv {
  TestEnv({QueryExecutor? executor}) : clock = FixedClock(testT0) {
    db = AppDatabase(executor ?? NativeDatabase.memory(), clock: clock);
    audit = AuditWriter(db, clock);
    users = UserRepository(db, audit, hasher);
  }

  final FixedClock clock;
  final hasher = const PasswordHasher.fast();
  late final AppDatabase db;
  late final AuditWriter audit;
  late final UserRepository users;

  Future<void> close() => db.close();

  /// A lodging set up as on a fresh install: the owner by the real first
  /// run (lodging name from [setup]), then the supervisor described by
  /// [setup] (no password change needed). Returns the supervisor.
  Future<UserAccount> createFirstSupervisor(SetupInput setup) async {
    owner = await users.createFirstOwner(
      testOwner.copyWith(lodgingName: setup.lodgingName),
    );
    final form = setup.normalized();
    final hash = await hasher.hash(form.password);
    final row = await audit.writeWithAudit(
      action: 'user.create',
      userId: owner!.id,
      body: (w) => w.insert(
        db.users,
        UsersCompanion.insert(
          fullName: form.fullName,
          username: form.username,
          passwordHash: hash,
          role: Role.supervisor.name,
          mustChangePassword: false,
        ),
      ),
    );
    return UserAccount(
      id: row.id,
      fullName: row.fullName,
      username: row.username,
      role: Role.supervisor,
      isActive: row.isActive,
      mustChangePassword: row.mustChangePassword,
    );
  }

  /// The owner, once [createFirstSupervisor] ran.
  UserAccount? owner;

  /// The bed board's clock tick; null (no timer) unless a test sets it.
  Duration? boardTick;

  /// Stands in for the print dialog and the Documents folder.
  final receiptOutput = FakeReceiptOutput();

  /// The main backup folder (a temporary one), or null: no backups, as on
  /// web. Set it before pumping the app.
  String? backupFolder;

  /// The backup check's interval; null (no timer) unless a test sets it.
  Duration? backupCheck;

  /// Stands in for the folder picker and Explorer.
  final backupShell = FakeBackupShell();

  /// The cloud, or null (sync not set up, as in a build without
  /// secrets.json). Set it before pumping the app. Sync's timers are off;
  /// tests push with `SyncEngine.pushNow()`.
  FakeCloud? cloud;

  /// Stands in for the Windows user's protected storage.
  final deskSecrets = MemoryDeskSecretStore();

  /// Provider overrides that run the real app against this environment.
  /// The idle-lock timer, the bed board's clock tick and the hourly backup
  /// check are off; tests call `IdleLock.check()`, set the clock or call
  /// `Backups.checkNow()` themselves.
  List<Override> get overrides => [
    appDatabaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(clock),
    passwordHasherProvider.overrideWithValue(hasher),
    idleCheckIntervalProvider.overrideWithValue(null),
    boardTickIntervalProvider.overrideWithValue(boardTick),
    receiptOutputProvider.overrideWithValue(receiptOutput),
    backupFolderProvider.overrideWithValue(switch (backupFolder) {
      final folder? => () async => folder,
      null => null,
    }),
    backupCheckIntervalProvider.overrideWithValue(backupCheck),
    backupShellProvider.overrideWithValue(backupShell),
    cloudProvider.overrideWithValue(cloud),
    deskSecretStoreProvider.overrideWithValue(deskSecrets),
    syncIntervalProvider.overrideWithValue(null),
  ];

  /// Until AD-4 adds user management, tests create receptionists directly
  /// through the writer. [fullName] defaults to `Desk <USERNAME>`.
  Future<UserAccount> addReceptionist(
    String username, {
    String password = 'desk-pass',
    bool mustChangePassword = false,
    bool isActive = true,
    String? fullName,
  }) async {
    final hash = await hasher.hash(password);
    final row = await audit.writeWithAudit(
      action: 'user.create',
      userId: null,
      body: (w) => w.insert(
        db.users,
        UsersCompanion.insert(
          fullName: fullName ?? 'Desk ${username.toUpperCase()}',
          username: username,
          passwordHash: hash,
          role: Role.receptionist.name,
          mustChangePassword: mustChangePassword,
          isActive: Value(isActive),
        ),
      ),
    );
    _passwords[row.id] = password;
    return UserAccount(
      id: row.id,
      fullName: row.fullName,
      username: row.username,
      role: Role.receptionist,
      isActive: row.isActive,
      mustChangePassword: row.mustChangePassword,
    );
  }

  /// The supervisor or owner counts the starting cash (Story B), once,
  /// before the first shift: [counted] whole KES, by [by] (default the
  /// owner from [createFirstSupervisor]).
  /// With an active receptionist, the first one co-signs with her own
  /// password, as at the desk (v2 PR 7b, decision 5).
  Future<void> startDrawer({int counted = 0, UserAccount? by}) async {
    final counter =
        by ?? owner ?? (throw StateError('createFirstSupervisor first'));
    final drawer = DrawerRepository(db, audit, hasher, clock);
    final cosigners = await drawer.startCosigners();
    final token = cosigners.isEmpty
        ? null
        : await drawer.cosign(
            counter,
            presentUserId: cosigners.first.id,
            password: _passwords[cosigners.first.id] ?? 'desk-pass',
            forStart: true,
          );
    await drawer.startDrawer(counter, counted: counted, token: token);
  }

  /// Each receptionist's password, for [startDrawer]'s co-sign.
  final _passwords = <String, String>{};

  /// Tells [startDrawer] the password of a receptionist made elsewhere
  /// (e.g. through StaffRepository).
  void rememberPassword(String userId, String password) =>
      _passwords[userId] = password;

  /// Counts the starting cash ([counted]) unless the drawer was counted
  /// already. Call it before pumping the app.
  Future<void> ensureDrawerStarted({int counted = 0}) async {
    if (!await ShiftRepository(db, audit).drawerStarted()) {
      await startDrawer(counted: counted);
    }
  }

  /// Opens [user]'s shift on this device, counting [startingCash] as the
  /// starting cash first if nobody has yet. The float is the drawer's, never
  /// typed.
  Future<OpenShift> openShift(UserAccount user, {int startingCash = 0}) async {
    final shifts = ShiftRepository(db, audit);
    if (!await shifts.drawerStarted()) {
      await startDrawer(counted: startingCash);
    }
    return shifts.openShift(user: user);
  }

  /// Closes [shiftId] through the blind count (Story B): [firstCount], then
  /// if it didn't match [counted] (default the same), then if that didn't
  /// match either, [reason].
  Future<void> closeShiftWith(
    UserAccount by,
    String shiftId, {
    required int firstCount,
    int? counted,
    String reason = 'Counted twice',
  }) async {
    final shifts = ShiftRepository(db, audit);
    if (await shifts.submitCount(by, shiftId, firstCount) is CountClosed) {
      return;
    }
    final second = await shifts.submitCount(by, shiftId, counted ?? firstCount);
    if (second is ReasonNeeded) {
      await shifts.closeWithReason(by, shiftId, reason);
    }
  }

  /// A supervisor added directly through the writer (no first run), e.g.
  /// to count the drawer in tests that have no owner.
  Future<UserAccount> addSupervisor(String username) async {
    final hash = await hasher.hash('super-pass');
    final row = await audit.writeWithAudit(
      action: 'user.create',
      userId: null,
      body: (w) => w.insert(
        db.users,
        UsersCompanion.insert(
          fullName: 'Supervisor ${username.toUpperCase()}',
          username: username,
          passwordHash: hash,
          role: Role.supervisor.name,
          mustChangePassword: false,
        ),
      ),
    );
    return UserAccount(
      id: row.id,
      fullName: row.fullName,
      username: row.username,
      role: Role.supervisor,
      isActive: row.isActive,
      mustChangePassword: row.mustChangePassword,
    );
  }

  late final guests = GuestsRepository(db, audit);
  late final checkIns = CheckInRepository(db, audit, guests);

  /// Checks a new "Test Guest" (0700000000) into [bedId] for [nights], paid
  /// in cash, through the real check-in (FD-4) at the bed's category price.
  /// Opens a shift for [by] first if this device has none. Returns the stay
  /// id.
  ///
  /// Inside `tester.runAsync` with the app running, open the shift before
  /// pumping the app: opening it here is a write that wakes the app's
  /// watched queries in fake time, and the reads after it then wait forever
  /// for the database lock.
  Future<String> checkIn(
    String bedId, {
    required UserAccount by,
    int nights = 1,
    String? mpesaCode,
  }) async => (await checkInBeds(
    [bedId],
    by: by,
    nights: nights,
    mpesaCode: mpesaCode,
  )).single;

  /// [bedIds] let together to one guest, one payment (BR-4: a stay each);
  /// as [checkIn]. Returns the stay ids, in [bedIds]' order. Paid in cash,
  /// or by M-Pesa with [mpesaCode].
  Future<List<String>> checkInBeds(
    List<String> bedIds, {
    required UserAccount by,
    int nights = 1,
    String? mpesaCode,
  }) async {
    final shifts = ShiftRepository(db, audit);
    if (await shifts.openShiftOnThisDevice() == null) await openShift(by);
    final let = <LetBed>[];
    for (final bedId in bedIds) {
      final row = await (db.select(db.beds).join([
        innerJoin(
          db.bedCategories,
          db.bedCategories.id.equalsExp(db.beds.categoryId),
        ),
      ])..where(db.beds.id.equals(bedId))).getSingle();
      final category = row.readTable(db.bedCategories);
      let.add(
        LetBed(
          bedId: bedId,
          categoryId: category.id,
          categoryName: category.name,
          pricePerNight: category.pricePerNight,
        ),
      );
    }
    const phone = '0700000000';
    final result = await checkIns.checkIn(
      by,
      CheckInRequest(
        guest: NewGuest(
          const GuestForm(
            fullName: 'Test Guest',
            phone: phone,
            idType: null,
            idNumber: '',
          ),
          phoneSharedWith: {
            for (final g in await guests.withPhone(phone)) g.id,
          },
        ),
        method: mpesaCode == null ? PaymentMethod.cash : PaymentMethod.paybill,
        mpesaCode: mpesaCode,
        shown: quoteCheckIn(
          checkInAt: clock.now(),
          nights: nights,
          checkout: const ClockTime(10, 0),
          beds: let,
        ),
      ),
    );
    return result.stayIds;
  }

  late final extensions = ExtendRepository(db, audit);

  /// Extends [stayId] by [nights] through the real extension (FD-6), paid
  /// in cash; [by] needs an open shift.
  Future<void> extend(
    String stayId, {
    required UserAccount by,
    int nights = 1,
  }) async {
    await extensions.extend(
      by,
      ExtendRequest(
        stayId: stayId,
        nights: nights,
        shownPaidUntil: (await checkOuts.stay(stayId)).stay.paidUntil,
        method: PaymentMethod.cash,
        mpesaCode: null,
      ),
    );
  }

  late final checkOuts = CheckOutRepository(db, audit);

  /// Checks [stayId] out now through the real checkout (FD-8): free, with a
  /// refund request, or with a late charge paid in cash, whichever applies.
  /// The bed is left `not_cleaned` (BR-9). [by] needs an open shift.
  Future<CheckOutResult> checkOut(
    String stayId, {
    required UserAccount by,
  }) async {
    final detail = await checkOuts.stay(stayId);
    final terms = checkoutTerms(
      detail.stay,
      clock.now(),
      await checkOuts.graceMinutes(),
    );
    return checkOuts.checkOut(
      by,
      CheckOutRequest(
        stayId: stayId,
        shown: terms,
        method: terms is LateCheckout ? PaymentMethod.cash : null,
      ),
    );
  }

  Future<List<AuditLogRow>> auditFor(String action) =>
      (db.select(db.auditLog)..where((a) => a.action.equals(action))).get();
}

/// The front-desk laptop: 1366×768 at 1:1.
const deskSize = Size(1366, 768);

/// The desk widths every screen must work at (v2 PR 3): the laptop, a
/// landscape 1024 and a portrait 768.
const deskSizes = [deskSize, Size(1024, 768), Size(768, 1024)];

/// Runs the real app on [env] at the desk's screen size, with any
/// [extraOverrides] on top.
Future<ProviderContainer> pumpDeskApp(
  WidgetTester tester,
  TestEnv env, {
  List<Override> extraOverrides = const [],
  Size size = deskSize,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [...env.overrides, ...extraOverrides],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const App()),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Lets work that does real file I/O (backups) finish: fake time never
/// completes it, so real time passes and the app pumps, in turns, until
/// [done].
Future<void> settleRealIo(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'the file work never finished');
  await tester.pumpAndSettle();
}

/// Scrolls the widget with [key] into view, then taps it.
Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  // A page leaving after its transition (v2 PR 3) closes its database
  // streams in the last frame, which queues a zero-length timer; run it.
  await tester.pump(Duration.zero);
}

/// Goes to [route] through the desk's navigation (v2 PR 3): its tab, or
/// the row in Setup ▾, or the drawer when the tabs don't fit
/// (they always collapse with the tests' wide placeholder font).
Future<void> tapNav(WidgetTester tester, String route) async {
  final row = find.byKey(ValueKey('nav.$route'));
  if (row.evaluate().isEmpty) {
    final menu = find.byKey(const ValueKey('shell.menu'));
    if (menu.evaluate().isNotEmpty) {
      await tester.tap(menu);
      await tester.pumpAndSettle();
    } else {
      for (final group in ['group.setup']) {
        final tab = find.byKey(ValueKey('nav.$group'));
        if (tab.evaluate().isEmpty) continue;
        await tester.tap(tab);
        await tester.pumpAndSettle();
        if (row.evaluate().isNotEmpty) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    }
  }
  await tapKey(tester, 'nav.$route');
}

/// Opens the user menu (avatar and name) and taps [key] in it: Close shift
/// (`shell.closeShift`), Change my password (`shell.changeMyPassword`).
Future<void> tapUserMenu(WidgetTester tester, String key) async {
  await tapKey(tester, 'shell.user');
  await tapKey(tester, key);
}

/// Taps [key] inside [scope], where the same key appears more than once
/// on screen (e.g. the Extend card's and the checkout's Cash / M-Pesa).
Future<void> tapKeyIn(WidgetTester tester, String scope, String key) async {
  final finder = find.descendant(
    of: find.byKey(ValueKey(scope)),
    matching: find.byKey(ValueKey(key)),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> enterKey(WidgetTester tester, String key, String text) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
}

Future<void> signInAs(
  WidgetTester tester,
  String username,
  String password,
) async {
  await enterKey(tester, 'login.username', username);
  await enterKey(tester, 'login.password', password);
  await tapKey(tester, 'login.submit');
}

String locationOf(ProviderContainer app) =>
    app.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

/// Loads the bundled fonts so tests measure real text widths (by default,
/// widget tests use a wide placeholder font, which would collapse the top
/// bar's tabs at 1366). `test/flutter_test_config.dart` calls it once per
/// test file, before any test runs; later calls reuse it.
Future<void> loadAppFonts() => _appFonts ??= _loadAppFonts();
Future<void>? _appFonts;

Future<void> _loadAppFonts() async {
  const families = {
    'Manrope': [
      'assets/fonts/manrope/manrope-regular.ttf',
      'assets/fonts/manrope/manrope-medium.ttf',
      'assets/fonts/manrope/manrope-semibold.ttf',
    ],
    'IBMPlexMono': [
      'assets/fonts/ibm_plex_mono/IBMPlexMono-Medium.ttf',
      'assets/fonts/ibm_plex_mono/IBMPlexMono-SemiBold.ttf',
    ],
    'PirataOne': ['assets/fonts/pirata_one/PirataOne-Regular.ttf'],
    'IMFellEnglishSC': ['assets/fonts/im_fell_english_sc/IMFeENsc28P.ttf'],
    // The icon fonts, as the app bundles them (FontManifest.json), so
    // screenshots show icons, not empty squares.
    'packages/lucide_icons_flutter/Lucide': [
      'packages/lucide_icons_flutter/assets/lucide.ttf',
    ],
    'MaterialIcons': ['fonts/MaterialIcons-Regular.otf'],
  };
  for (final MapEntry(key: family, value: files) in families.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load(file));
    }
    await loader.load();
  }
}

/// Answers the folder picker with [pick] (null: cancelled) and records
/// folders opened in Explorer.
class FakeBackupShell implements BackupShell {
  String? pick;
  final opened = <String>[];

  @override
  Future<String?> pickFolder() async => pick;

  @override
  Future<void> openFolder(String path) async => opened.add(path);
}

/// Records what would have been printed or saved. [printResult] false acts
/// like a cancelled print dialog.
class FakeReceiptOutput implements ReceiptOutput {
  bool printResult = true;
  final printed = <String>[];
  final saved = <String>[];
  final opened = <String>[];
  Uint8List? lastPdf;

  @override
  Future<bool> print(Uint8List pdf, {required String name}) async {
    lastPdf = pdf;
    if (printResult) printed.add(name);
    return printResult;
  }

  @override
  Future<String> save(
    Uint8List pdf, {
    required String folder,
    required String file,
  }) async {
    lastPdf = pdf;
    const documents = r'C:\Users\Desk\Documents';
    final path = [documents, folder, file].join(r'\');
    saved.add(path);
    return path;
  }

  @override
  Future<void> openFolder(String path) async => opened.add(path);
}
