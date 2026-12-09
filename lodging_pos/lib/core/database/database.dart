import 'package:drift/drift.dart';
import 'package:drift/internal/versioned_schema.dart';
import 'package:uuid/uuid.dart';

import '../clock/clock.dart';
import 'category_colours.dart';
import 'database.steps.dart';
import 'seed.dart';
import 'tables/admin_tables.dart';
import 'tables/desk_tables.dart';
import 'tables/setup_tables.dart';
import 'tables/system_tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    // Setup (the supervisor's)
    Users,
    Settings,
    BedCategories,
    Rooms,
    Beds,
    Housekeepers,
    // Front desk (desk owns)
    Guests,
    Shifts,
    DrawerEvents,
    Stays,
    Payments,
    StayCharges,
    Refunds,
    HousekeepingTasks,
    InventoryMovements,
    PriceRequests,
    // Records only the supervisor or owner decides on
    Voids,
    RefundDecisions,
    PriceDecisions,
    CashReviews,
    Expenses,
    InventoryItems,
    // System
    AuditLog,
    Outbox,
    Device,
    ReceiptCounter,
    SyncState,
  ],
  include: {'triggers.drift'},
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {required this._clock, this._beforeMigration});

  final Clock _clock;

  /// Runs once before any migration, with the version the file is at: the
  /// app copies the file aside (`<file>.v1.bak`). Null for in-memory
  /// databases.
  final BeforeMigration? _beforeMigration;
  String? _deviceId;

  /// v1 is frozen as of 16 Oct 2026; v2 (FD-4) adds the category to each
  /// stay charge, v3 (FD-6) the room and bed to each stay, v4 (FD-9) task
  /// cancelling, v5 (FD-11) the shift close details, v6 the roles, v7 the
  /// refund payout phone, v8 price requests, v9 the local sync bookkeeping,
  /// v10 the blind close and the drawer's ledger (Story B), v11 the cash
  /// reviews (Story B3).
  /// Snapshots:
  /// `drift_schemas/app_database/`.
  /// For every schema change: bump this, change the tables, run
  /// `dart run drift_dev make-migrations`, add the generated step to
  /// [_steps], and fill `test/drift/app_database/migration_test.dart` with
  /// rows that must survive. New NOT NULL columns get a default or a
  /// backfill in their step. Never edit an applied migration (CLAUDE.md).
  @override
  int get schemaVersion => 13;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => transaction(() async {
      await m.createAll();
      await seedV1(this, deviceId: const Uuid().v4(), now: _clock.now());
    }),
    onUpgrade: _upgrade,
    beforeOpen: (details) async {
      await _configureConnection();
      await customStatement('PRAGMA foreign_keys = ON');
      // A new setting added since this file was made starts at its default.
      if (details.hadUpgrade) {
        await insertMissingSettings(this, now: _clock.now());
      }
    },
  );

  /// Every upgrade, in one transaction: the generated steps in order
  /// ([_steps], from `make-migrations`), then a foreign key check over the
  /// whole file, then the new version number. If any of it fails, nothing
  /// changes and the file stays at its old version.
  ///
  /// Foreign keys are off while the steps run, so a step may rebuild a table
  /// (`alterTable`) that other rows point to; the pragma only works outside a
  /// transaction. `beforeOpen` turns them back on.
  Future<void> _upgrade(Migrator m, int from, int to) async {
    if (from > to) {
      throw StateError(
        'This database is v$from, made by a newer version of the app '
        '(this one knows up to v$to).',
      );
    }
    await _configureConnection();
    await _beforeMigration?.call(this, from);
    await customStatement('PRAGMA foreign_keys = OFF');
    await transaction(() async {
      await VersionedSchema.runMigrationSteps(
        migrator: m,
        from: from,
        to: to,
        steps: _steps,
      );
      final broken = await customSelect('PRAGMA foreign_key_check').get();
      if (broken.isNotEmpty) {
        throw MigrationFailed(from, to, [
          for (final row in broken)
            '${row.data['table']} row ${row.data['rowid']} → '
                '${row.data['parent']}',
        ]);
      }
      // Inside the transaction, so the version moves with the data.
      await customStatement('PRAGMA user_version = $to');
    });
  }

  /// WAL journal with `synchronous = FULL`: every commit is synced to disk
  /// before it returns, so a power cut can't lose a committed payment (WAL
  /// alone, at its usual NORMAL, may drop the last commits). Runs before a
  /// migration and on every open, outside any transaction (journal_mode
  /// can't change inside one). An in-memory database stays in `memory`
  /// journal mode; `synchronous` still applies.
  Future<void> _configureConnection() async {
    await customStatement('PRAGMA journal_mode = WAL');
    await customStatement('PRAGMA synchronous = FULL');
  }

  /// One step per version (`database.steps.dart`). Never edit a step once
  /// it has shipped; add the next one.
  static final _steps = migrationSteps(
    // v2 (FD-4): each charge keeps its bed's category, id and name, as at
    // check-in. Rebuilding the table fills both for existing rows from the
    // stay's bed (an UPDATE would trip the charges' triggers).
    from1To2: (m, schema) async {
      final charges = schema.stayCharges;
      CustomExpression<String> fromBed(String column) => CustomExpression(
        '(SELECT bed_categories.$column FROM stays '
        'JOIN beds ON beds.id = stays.bed_id '
        'JOIN bed_categories ON bed_categories.id = beds.category_id '
        'WHERE stays.id = stay_charges.stay_id)',
      );
      await m.alterTable(
        TableMigration(
          charges,
          newColumns: [charges.categoryId, charges.categoryName],
          columnTransformer: {
            charges.categoryId: fromBed('id'),
            charges.categoryName: fromBed('name'),
          },
        ),
      );
    },
    // v3 (FD-6): each stay keeps its room number and bed label as at
    // check-in, filled for existing stays from their bed and room.
    from2To3: (m, schema) async {
      final stays = schema.stays;
      await m.alterTable(
        TableMigration(
          stays,
          newColumns: [stays.roomNumber, stays.bedLabel],
          columnTransformer: {
            stays.roomNumber: const CustomExpression<String>(
              '(SELECT rooms.room_number FROM beds '
              'JOIN rooms ON rooms.id = beds.room_id '
              'WHERE beds.id = stays.bed_id)',
            ),
            stays.bedLabel: const CustomExpression<String>(
              '(SELECT beds.label FROM beds WHERE beds.id = stays.bed_id)',
            ),
          },
        ),
      );
    },
    // v4 (FD-9): a cleaning task can be cancelled (its bed or room closed).
    // Both new columns start empty: no task was cancelled before. The
    // rebuild puts back the old "one open task per bed" index, so it's
    // replaced with the new one that also leaves out cancelled tasks.
    from3To4: (m, schema) async {
      final tasks = schema.housekeepingTasks;
      await m.alterTable(
        TableMigration(
          tasks,
          newColumns: [tasks.cancelledAt, tasks.cancelledBy],
        ),
      );
      await m.drop(schema.housekeepingTasksOneOpenPerBed);
      await m.createIndex(schema.housekeepingTasksOneOpenPerBed);
    },
    // v5 (FD-11): a shift keeps its blind first count, a note and who closed
    // it, and can never change once closed. Shifts closed before v5 had no
    // recount and could only be closed by their own user, so they get
    // first_count = counted_cash and closed_by = user_id; open ones stay
    // empty. The trigger is created after the rebuild has copied the rows.
    from4To5: (m, schema) async {
      final shifts = schema.shifts;
      await m.alterTable(
        TableMigration(
          shifts,
          newColumns: [shifts.firstCount, shifts.closeNote, shifts.closedBy],
          columnTransformer: {
            shifts.firstCount: const CustomExpression<int>(
              "CASE WHEN status = 'closed' THEN counted_cash END",
            ),
            shifts.closedBy: const CustomExpression<String>(
              "CASE WHEN status = 'closed' THEN user_id END",
            ),
          },
        ),
      );
      await m.createTrigger(schema.shiftsClosedFinal);
    },
    // v6 (roles): the `admin` role is now `supervisor`, and `owner` joins
    // the CHECK. The rebuild copies the rows with the new name, so no UPDATE
    // runs (none would get past the users' updated_at trigger) and no row's
    // timestamps change. Old audit rows keep "admin": history isn't edited.
    from5To6: (m, schema) async {
      final users = schema.users;
      await m.alterTable(
        TableMigration(
          users,
          columnTransformer: {
            users.role: const CustomExpression<String>(
              "CASE WHEN role = 'admin' THEN 'supervisor' ELSE role END",
            ),
          },
        ),
      );
    },
    // v7 (AD-7): an M-Pesa refund payout keeps the phone it was sent to,
    // required for M-Pesa and null for cash (CHECK). A payout made before
    // v7 (none through the app) gets its guest's phone. The rebuild puts
    // back the old "paid once" trigger, so it's replaced with the one that
    // also guards the phone.
    from6To7: (m, schema) async {
      final refunds = schema.refunds;
      await m.alterTable(
        TableMigration(
          refunds,
          newColumns: [refunds.payoutPhone],
          columnTransformer: {
            refunds.payoutPhone: const CustomExpression<String>(
              "CASE WHEN method = 'paybill' THEN (SELECT guests.phone "
              'FROM stays JOIN guests ON guests.id = stays.guest_id '
              'WHERE stays.id = refunds.stay_id) END',
            ),
          },
        ),
      );
      await m.drop(schema.refundsPaidOnce);
      await m.createTrigger(schema.refundsPaidOnce);
    },
    // v8 (price requests): the supervisor's requests and the owner's
    // decisions, two new tables that start empty, with their guards.
    from7To8: (m, schema) async {
      await m.createTable(schema.priceRequests);
      await m.createTable(schema.priceDecisions);
      await m.createIndex(schema.priceRequestsCategory);
      for (final trigger in [
        schema.priceRequestsStampedUpdate,
        schema.priceDecisionsStampedUpdate,
        schema.priceRequestsNoDelete,
        schema.priceDecisionsNoDelete,
        schema.priceDecisionsNoUpdate,
        schema.priceRequestsOpenOnInsert,
        schema.priceRequestsOneOpen,
        schema.priceRequestsFixedTerms,
        schema.priceRequestsWithdrawnOnce,
        schema.priceRequestsWithdrawUndecided,
        schema.priceDecisionsNotWithdrawn,
      ]) {
        await m.createTrigger(trigger);
      }
    },
    // v9 (sync-1): the desk's sync bookkeeping, local only; starts empty
    // (not connected).
    from8To9: (m, schema) async {
      await m.createTable(schema.syncState);
    },
    // v10 (Story B): a shift may hold its first count while open (the
    // rebuild takes the relaxed CHECK and puts back the shift triggers),
    // says whether its close needs review and which count its float came
    // from; and the drawer's own counts. Shifts closed before v10 need no
    // review (they were closed under the old rules) and have no
    // `opened_from`: the chain shows where their floats don't follow.
    from9To10: (m, schema) async {
      final shifts = schema.shifts;
      await m.alterTable(
        TableMigration(
          shifts,
          newColumns: [shifts.needsReview, shifts.openedFrom],
        ),
      );
      await m.createTable(schema.drawerEvents);
      await m.createTrigger(schema.drawerEventsNoUpdate);
      await m.createTrigger(schema.drawerEventsNoDelete);
    },
    // v11 (Story B3): the cash reviews, a new table that starts empty (the
    // decisions come from the cloud or this desk), with its guards.
    from10To11: (m, schema) async {
      await m.createTable(schema.cashReviews);
      await m.createTrigger(schema.cashReviewsNoUpdate);
      await m.createTrigger(schema.cashReviewsNoDelete);
    },
    // v12 (v2 PR 4): each category has a colour key. Rebuilding the table
    // fills it for existing rows, the seeded categories by id (VIP gold,
    // Deluxe violet, Comfort teal, Normal slate) and any other slate; an
    // UPDATE would trip the triggers on updated_at. The cloud's migration
    // (20261124000000_category_colours.sql) fills its rows the same way.
    from11To12: (m, schema) async {
      final categories = schema.bedCategories;
      await m.alterTable(
        TableMigration(
          categories,
          newColumns: [categories.colour],
          columnTransformer: {
            categories.colour: CustomExpression<String>(_seedColourCase()),
          },
        ),
      );
    },
    // v13 (story/desk-db-guards-4): what a catch-up sorts out. A receipt's
    // first number (payments, refunds), a shift open after a restore
    // (exempt from the one-open-shift index), a bed's restore warning; all
    // empty or false for existing rows. The refund trigger allows the one
    // renumbering. The cloud's migration is
    // 20261209000000_restore_clashes.sql.
    from12To13: (m, schema) async {
      await m.addColumn(schema.payments, schema.payments.firstReceiptNumber);
      await m.addColumn(schema.refunds, schema.refunds.firstReceiptNumber);
      await m.addColumn(schema.shifts, schema.shifts.afterRestore);
      await m.addColumn(schema.beds, schema.beds.restoreWarning);
      await m.drop(schema.shiftsOneOpenPerDevice);
      await m.createIndex(schema.shiftsOneOpenPerDevice);
      await m.drop(schema.refundsPaidOnce);
      await m.createTrigger(schema.refundsPaidOnce);
    },
  );

  Future<void>? _closing;

  /// Safe to call more than once: a test-database reset closes it before
  /// its provider does.
  @override
  Future<void> close() => _closing ??= super.close();

  /// This install's device id, stamped on every synced row it writes.
  Future<String> deviceId() async =>
      _deviceId ??= (await select(device).getSingle()).deviceId;

  /// A fresh install takes back a dead disk's device id [id], before it
  /// holds any work of its own (story/desk-db-guards-3): the cloud knows
  /// the desk's records, its receipt numbers and its account by it.
  Future<void> adoptDeviceId(String id) async {
    final old = await deviceId();
    if (old == id) return;
    await transaction(() async {
      final mine = await select(device).getSingle();
      await into(
        device,
      ).insert(DeviceCompanion.insert(deviceId: id, createdAt: mine.createdAt));
      await (update(receiptCounter)..where((c) => c.deviceId.equals(old)))
          .write(ReceiptCounterCompanion(deviceId: Value(id)));
      await (delete(device)..where((d) => d.deviceId.equals(old))).go();
    });
    _deviceId = id;
  }
}

/// `CASE id WHEN '<vip id>' THEN 'gold' … ELSE 'slate' END`: a category's
/// colour from its id ([seedCategoryColours]), for the v12 migration.
String _seedColourCase() {
  final whens = [
    for (final MapEntry(:key, :value) in seedCategoryColours.entries)
      "WHEN '$key' THEN '$value'",
  ];
  return "CASE id ${whens.join(' ')} ELSE '$defaultCategoryColour' END";
}

/// Called with the open database and the version its file is at, before a
/// migration starts.
typedef BeforeMigration = Future<void> Function(AppDatabase db, int from);

/// A migration left foreign keys pointing nowhere, so it was rolled back
/// and the file kept its old version.
class MigrationFailed implements Exception {
  const MigrationFailed(this.from, this.to, this.problems);
  final int from;
  final int to;

  /// One line per broken foreign key: table, row and the table it points to.
  final List<String> problems;

  @override
  String toString() =>
      'The upgrade from v$from to v$to was undone: ${problems.length} broken '
      'foreign keys (${problems.join('; ')}).';
}
