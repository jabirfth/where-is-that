import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'database.steps.dart';

part 'database.g.dart';

/// Where items are stored, such as "Garage shelf", possibly inside another
/// place.
@DataClassName('Place')
@TableIndex(name: 'places_parent_name', columns: {#parentId, #nameKey})
class Places extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 100)();

  /// [searchKey] of [name]. Unique among live siblings, which the
  /// repository checks: a removal may leave two siblings with one name.
  TextColumn get nameKey => text()();

  /// The place this one is inside; null for a top-level place.
  TextColumn get parentId => text().nullable().references(Places, #id)();

  /// Milliseconds since epoch, UTC.
  IntColumn get lastUsedAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Set when the place is removed; the row stays as a deletion marker.
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Something the owner wants to find again.
@DataClassName('Item')
@TableIndex(name: 'items_updated_at', columns: {#updatedAt})
@TableIndex(name: 'items_place_id', columns: {#placeId})
class Items extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().nullable().withLength(max: 100)();

  /// [searchKey] of [name], empty when there is no name.
  TextColumn get nameKey => text().withDefault(const Constant(''))();
  TextColumn get placeId => text().nullable().references(Places, #id)();

  /// File name of the photo copy, `<photoId>.<ext>`; null once a delete is
  /// final.
  TextColumn get photoFile => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Places, Items])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens the database file in the app's private support folder.
  factory AppDatabase.open() => AppDatabase(
    driftDatabase(
      name: 'where_is_that',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    ),
  );

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // Rebuilding a table while foreign keys are checked would fail or
      // cascade; drift recommends switching them off around migrations.
      await customStatement('PRAGMA foreign_keys = OFF');
      await transaction(() => _upgrade(m, from, to));
      final broken = await customSelect('PRAGMA foreign_key_check').get();
      if (broken.isNotEmpty) {
        throw StateError('Foreign keys broken by the migration: $broken');
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  static final _upgrade = stepByStep(
    from1To2: (m, schema) async {
      // Adds parentId and deletedAt, drops the unique name key: SQLite
      // cannot drop a constraint, so the table is rebuilt with every row.
      await m.alterTable(
        TableMigration(
          schema.places,
          newColumns: [schema.places.parentId, schema.places.deletedAt],
        ),
      );
      await m.createIndex(schema.placesParentName);
    },
  );
}
