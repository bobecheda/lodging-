// drift column checks refer to their own column by design.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';

import 'common.dart';

// Setup tables: owned by the supervisor.

@DataClassName('UserRow')
class Users extends Table with SyncedColumns {
  TextColumn get fullName => text()();

  /// Stored trimmed and lowercase, so UNIQUE is case-insensitive.
  TextColumn get username => text().customConstraint(
    'NOT NULL UNIQUE CHECK (username = lower(trim(username)))',
  )();
  TextColumn get passwordHash => text()();

  /// v6: `admin` became `supervisor`, and `owner` was added.
  TextColumn get role =>
      text().check(role.isIn(['owner', 'supervisor', 'receptionist']))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get mustChangePassword => boolean()();
}

/// The one synced table without an `id`: `key` is the primary key and sync
/// upserts by `key`.
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  TextColumn get updatedBy => text().nullable().references(Users, #id)();
  // Stamped by writeWithAudit, as in SyncedColumns.
  DateTimeColumn get createdAt => dateTime().clientDefault(
    () => throw StateError('must be stamped by writeWithAudit'),
  )();
  DateTimeColumn get updatedAt => dateTime().clientDefault(
    () => throw StateError('must be stamped by writeWithAudit'),
  )();
  TextColumn get deviceId => text().clientDefault(
    () => throw StateError('must be stamped by writeWithAudit'),
  )();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Names are stored trimmed, 1–30 characters, unique ignoring case. Prices
/// are whole KES 1–100,000 per night (AD-3).
@DataClassName('BedCategoryRow')
class BedCategories extends Table with SyncedColumns {
  TextColumn get name => text().customConstraint(
    'NOT NULL UNIQUE COLLATE NOCASE '
    'CHECK (name = trim(name) AND length(name) BETWEEN 1 AND 30)',
  )();
  IntColumn get pricePerNight =>
      integer().check(pricePerNight.isBetweenValues(1, 100000))();
  IntColumn get sortOrder => integer()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// The category's colour key on room cards and charts (v2 PR 4, schema
  /// v12): one of `categoryColourKeys`, default `defaultCategoryColour`.
  /// Literals here, because drift copies them into the generated schema
  /// snapshots; `test/core/database/category_colours_test.dart` keeps them
  /// equal to the constants.
  TextColumn get colour => text()
      .withDefault(const Constant('slate'))
      .check(
        colour.isIn(const [
          'gold',
          'violet',
          'teal',
          'slate',
          'plum',
          'bronze',
        ]),
      )();
}

@DataClassName('RoomRow')
class Rooms extends Table with SyncedColumns {
  /// Stored trimmed and uppercase, so "3a" and "3A" are the same room.
  TextColumn get roomNumber => text().customConstraint(
    'NOT NULL UNIQUE CHECK (room_number = upper(trim(room_number)))',
  )();
  TextColumn get floor => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// At most 2 beds per room, active or not: `label` is A or B and unique per
/// room. A bed under repair is deactivated and later reactivated (or
/// re-categorised), never replaced by a new row.
@DataClassName('BedRow')
class Beds extends Table with SyncedColumns {
  TextColumn get roomId => text().references(Rooms, #id)();
  TextColumn get label => text().check(label.isIn(['A', 'B']))();
  TextColumn get categoryId => text().references(BedCategories, #id)();
  TextColumn get cleanliness =>
      text().check(cleanliness.isIn(['clean', 'not_cleaned']))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// v13 (story/desk-db-guards-4): a catch-up found this bed let both here
  /// and in the cloud; one plain line saying so. The board shows it in red
  /// until someone at the desk checks the bed (`bed.restore_checked`).
  TextColumn get restoreWarning => text().nullable()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {roomId, label},
  ];
}

@DataClassName('HousekeeperRow')
class Housekeepers extends Table with SyncedColumns {
  TextColumn get fullName => text()();
  TextColumn get phone => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}
