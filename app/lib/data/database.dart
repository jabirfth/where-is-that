import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

part 'database.g.dart';

/// Where items are stored, such as "Garage shelf".
@DataClassName('Place')
class Places extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 100)();

  /// [searchKey] of [name]; unique, so places differing only by case,
  /// accents or spaces cannot both exist.
  TextColumn get nameKey => text().unique()();

  /// Milliseconds since epoch, UTC.
  IntColumn get lastUsedAt => integer()();
  IntColumn get updatedAt => integer()();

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
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
