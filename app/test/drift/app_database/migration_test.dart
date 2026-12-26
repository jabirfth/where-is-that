// dart format width=80
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';

import 'generated/schema.dart';
import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('schema migrations', () {
    // Every upgrade path must give exactly the schema of the target version.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('1 to 2: places become top-level, items are unchanged', () async {
    const oldPlaces = [
      v1.PlacesData(
        id: 'p1',
        name: 'Garage shelf',
        nameKey: 'garage shelf',
        lastUsedAt: 2000,
        updatedAt: 2000,
      ),
      v1.PlacesData(
        id: 'p2',
        name: 'Attic box 3',
        nameKey: 'attic box 3',
        lastUsedAt: 1000,
        updatedAt: 1500,
      ),
    ];
    const expectedPlaces = [
      v2.PlacesData(
        id: 'p1',
        name: 'Garage shelf',
        nameKey: 'garage shelf',
        lastUsedAt: 2000,
        updatedAt: 2000,
      ),
      v2.PlacesData(
        id: 'p2',
        name: 'Attic box 3',
        nameKey: 'attic box 3',
        lastUsedAt: 1000,
        updatedAt: 1500,
      ),
    ];

    const oldItems = [
      v1.ItemsData(
        id: 'i1',
        name: 'Spare keys',
        nameKey: 'spare keys',
        placeId: 'p1',
        photoFile: 'a.jpg',
        createdAt: 100,
        updatedAt: 200,
      ),
      v1.ItemsData(
        id: 'i2',
        nameKey: '',
        photoFile: 'b.heic',
        createdAt: 300,
        updatedAt: 300,
      ),
      // A finished delete: kept as a marker.
      v1.ItemsData(
        id: 'i3',
        nameKey: '',
        createdAt: 400,
        updatedAt: 500,
        deletedAt: 450,
      ),
    ];
    const expectedItems = [
      v2.ItemsData(
        id: 'i1',
        name: 'Spare keys',
        nameKey: 'spare keys',
        placeId: 'p1',
        photoFile: 'a.jpg',
        createdAt: 100,
        updatedAt: 200,
      ),
      v2.ItemsData(
        id: 'i2',
        nameKey: '',
        photoFile: 'b.heic',
        createdAt: 300,
        updatedAt: 300,
      ),
      v2.ItemsData(
        id: 'i3',
        nameKey: '',
        createdAt: 400,
        updatedAt: 500,
        deletedAt: 450,
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.places, oldPlaces);
        batch.insertAll(oldDb.items, oldItems);
      },
      validateItems: (newDb) async {
        final places = await (newDb.select(
          newDb.places,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
        expect(places, expectedPlaces);
        final items = await (newDb.select(
          newDb.items,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
        expect(items, expectedItems);
        final broken = await newDb
            .customSelect('PRAGMA foreign_key_check')
            .get();
        expect(broken, isEmpty);
      },
    );
  });

  test('2 to 3: detail stamps, photo id and purged flag are filled', () async {
    const oldPlaces = [
      v2.PlacesData(
        id: 'p1',
        name: 'Garage',
        nameKey: 'garage',
        lastUsedAt: 2000,
        updatedAt: 2100,
      ),
      v2.PlacesData(
        id: 'p2',
        name: 'Shelf',
        nameKey: 'shelf',
        parentId: 'p1',
        lastUsedAt: 1000,
        updatedAt: 3000,
        deletedAt: 2900,
      ),
    ];
    const expectedPlaces = [
      v3.PlacesData(
        id: 'p1',
        name: 'Garage',
        nameKey: 'garage',
        lastUsedAt: 2000,
        updatedAt: 2100,
        nameAt: 2100,
        parentAt: 2100,
        deletedChangedAt: 2100,
      ),
      v3.PlacesData(
        id: 'p2',
        name: 'Shelf',
        nameKey: 'shelf',
        parentId: 'p1',
        lastUsedAt: 1000,
        updatedAt: 3000,
        deletedAt: 2900,
        nameAt: 3000,
        parentAt: 3000,
        deletedChangedAt: 2900,
      ),
    ];

    const oldItems = [
      v2.ItemsData(
        id: 'i1',
        name: 'Spare keys',
        nameKey: 'spare keys',
        placeId: 'p1',
        photoFile: 'abc.jpg',
        createdAt: 100,
        updatedAt: 200,
      ),
      // Deleted, undo time not over when the app stopped: not purged.
      v2.ItemsData(
        id: 'i2',
        nameKey: '',
        photoFile: 'def.heic',
        createdAt: 300,
        updatedAt: 300,
        deletedAt: 350,
      ),
      // A finished delete.
      v2.ItemsData(
        id: 'i3',
        nameKey: '',
        createdAt: 400,
        updatedAt: 500,
        deletedAt: 450,
      ),
    ];
    const expectedItems = [
      v3.ItemsData(
        id: 'i1',
        name: 'Spare keys',
        nameKey: 'spare keys',
        placeId: 'p1',
        photoFile: 'abc.jpg',
        photoId: 'abc',
        createdAt: 100,
        updatedAt: 200,
        nameAt: 200,
        placeAt: 200,
        deletedChangedAt: 200,
        purged: 0,
      ),
      v3.ItemsData(
        id: 'i2',
        nameKey: '',
        photoFile: 'def.heic',
        photoId: 'def',
        createdAt: 300,
        updatedAt: 300,
        deletedAt: 350,
        nameAt: 300,
        placeAt: 300,
        deletedChangedAt: 350,
        purged: 0,
      ),
      v3.ItemsData(
        id: 'i3',
        nameKey: '',
        createdAt: 400,
        updatedAt: 500,
        deletedAt: 450,
        nameAt: 500,
        placeAt: 500,
        deletedChangedAt: 450,
        purged: 1,
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 2,
      newVersion: 3,
      createOld: v2.DatabaseAtV2.new,
      createNew: v3.DatabaseAtV3.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.places, oldPlaces);
        batch.insertAll(oldDb.items, oldItems);
      },
      validateItems: (newDb) async {
        final places = await (newDb.select(
          newDb.places,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
        expect(places, expectedPlaces);
        final items = await (newDb.select(
          newDb.items,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
        expect(items, expectedItems);
        expect(await newDb.select(newDb.localSettings).get(), isEmpty);
        final broken = await newDb
            .customSelect('PRAGMA foreign_key_check')
            .get();
        expect(broken, isEmpty);
      },
    );
  });

  test('3 to 4: no photo is a copy, shared settings start empty', () async {
    const oldPlaces = [
      v3.PlacesData(
        id: 'p1',
        name: 'Garage',
        nameKey: 'garage',
        lastUsedAt: 2000,
        updatedAt: 2100,
        nameAt: 2100,
        parentAt: 2100,
        deletedChangedAt: 2100,
      ),
    ];
    const oldItems = [
      v3.ItemsData(
        id: 'i1',
        name: 'Spare keys',
        nameKey: 'spare keys',
        placeId: 'p1',
        photoFile: 'abc.jpg',
        photoId: 'abc',
        createdAt: 100,
        updatedAt: 200,
        nameAt: 200,
        placeAt: 200,
        deletedChangedAt: 200,
        purged: 0,
      ),
      // From another phone: no photo here yet.
      v3.ItemsData(
        id: 'i2',
        nameKey: '',
        photoId: 'remote',
        createdAt: 300,
        updatedAt: 300,
        nameAt: 300,
        placeAt: 300,
        deletedChangedAt: 300,
        purged: 0,
      ),
    ];
    const oldSettings = [v3.LocalSettingsData(key: 'deviceId', value: 'd1')];

    await verifier.testWithDataIntegrity(
      oldVersion: 3,
      newVersion: 4,
      createOld: v3.DatabaseAtV3.new,
      createNew: v4.DatabaseAtV4.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.places, oldPlaces);
        batch.insertAll(oldDb.items, oldItems);
        batch.insertAll(oldDb.localSettings, oldSettings);
      },
      validateItems: (newDb) async {
        final places = await newDb.select(newDb.places).get();
        expect(places, [
          for (final p in oldPlaces) v4.PlacesData.fromJson(p.toJson()),
        ]);
        final items = await (newDb.select(
          newDb.items,
        )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
        expect(items, [
          for (final i in oldItems)
            v4.ItemsData.fromJson({...i.toJson(), 'photoIsCopy': 0}),
        ]);
        expect(await newDb.select(newDb.localSettings).get(), [
          for (final s in oldSettings)
            v4.LocalSettingsData.fromJson(s.toJson()),
        ]);
        expect(await newDb.select(newDb.sharedSettings).get(), isEmpty);
        final broken = await newDb
            .customSelect('PRAGMA foreign_key_check')
            .get();
        expect(broken, isEmpty);
      },
    );
  });

  test(
    'two top-level places may share a name key after the upgrades',
    () async {
      final schema = await verifier.schemaAt(1);
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 4);
      await db.customStatement(
        'INSERT INTO places (id, name, name_key, last_used_at, updated_at, '
        "name_at, parent_at, deleted_changed_at) VALUES "
        "('a', 'Box 1', 'box 1', 1, 1, 1, 1, 1), ('b', 'Box 1', 'box 1', 1, 1, 1, 1, 1)",
      );
      expect(await db.select(db.places).get(), hasLength(2));
      await db.close();
    },
  );
}
