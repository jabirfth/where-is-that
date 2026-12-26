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

  /// The largest stamp of the row.
  IntColumn get updatedAt => integer()();

  /// Set when the place is removed; the row stays as a deletion marker.
  IntColumn get deletedAt => integer().nullable()();

  /// Stamps of the last change to each detail, for sync: see
  /// specs/004-cloud-sync/data-model.md.
  IntColumn get nameAt => integer()();
  IntColumn get parentAt => integer()();

  /// Stamp of the last remove or undo.
  IntColumn get deletedChangedAt => integer()();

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

  /// Identity of the photo, fixed at creation and synced; the stem of
  /// [photoFile] on the phone that took it.
  TextColumn get photoId => text().nullable()();
  IntColumn get createdAt => integer()();

  /// The largest stamp of the row.
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// Stamps of the last change to each detail, for sync.
  IntColumn get nameAt => integer()();
  IntColumn get placeAt => integer()();

  /// Stamp of the last delete or undo.
  IntColumn get deletedChangedAt => integer()();

  /// True once a delete is final: photo removed, details cleared.
  BoolColumn get purged => boolean().withDefault(const Constant(false))();

  /// True when [photoFile] is a compressed copy fetched from the cloud,
  /// false when it is the photo taken on this phone. Device-only: see
  /// specs/005-photo-sync/data-model.md.
  BoolColumn get photoIsCopy => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Device-only state, never synced: see `local_settings.dart`.
@DataClassName('LocalSetting')
class LocalSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Settings shared by every phone on the account, each with the stamp of
/// its last change, so that the latest change wins in a merge.
@DataClassName('SharedSetting')
class SharedSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get at => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Places, Items, LocalSettings, SharedSettings])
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
  int get schemaVersion => 4;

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
    from2To3: (m, schema) async {
      // Detail stamps start at the row's last change, the deletion stamp at
      // the deletion; see specs/004-cloud-sync/data-model.md.
      final places = schema.places;
      final placesUpdated = places.updatedAt;
      await m.alterTable(
        TableMigration(
          places,
          newColumns: [places.nameAt, places.parentAt, places.deletedChangedAt],
          columnTransformer: {
            places.nameAt: placesUpdated,
            places.parentAt: placesUpdated,
            places.deletedChangedAt: coalesce([
              places.deletedAt,
              placesUpdated,
            ]),
          },
        ),
      );
      final items = schema.items;
      final itemsUpdated = items.updatedAt;
      // The stem of `photoFile`: everything before its last dot.
      final photoId = CustomExpression<String>(
        "CASE WHEN photo_file IS NULL THEN NULL "
        "WHEN instr(photo_file, '.') = 0 THEN photo_file "
        "ELSE rtrim(rtrim(photo_file, replace(photo_file, '.', '')), '.') END",
      );
      await m.alterTable(
        TableMigration(
          items,
          newColumns: [
            items.photoId,
            items.nameAt,
            items.placeAt,
            items.deletedChangedAt,
            items.purged,
          ],
          columnTransformer: {
            items.photoId: photoId,
            items.nameAt: itemsUpdated,
            items.placeAt: itemsUpdated,
            items.deletedChangedAt: coalesce([items.deletedAt, itemsUpdated]),
            items.purged: CustomExpression<bool>(
              'CASE WHEN deleted_at IS NOT NULL AND photo_file IS NULL '
              'THEN 1 ELSE 0 END',
            ),
          },
        ),
      );
      await m.createTable(schema.localSettings);
    },
    from3To4: (m, schema) async {
      // Before increment 4 no photo was ever fetched: every local photo is
      // the original. See specs/005-photo-sync/data-model.md.
      await m.addColumn(schema.items, schema.items.photoIsCopy);
      await m.createTable(schema.sharedSettings);
    },
  );
}
