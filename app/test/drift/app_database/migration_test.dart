// dart format width=80
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';

import 'generated/schema.dart';
import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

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

  test(
    '2: two top-level places may share a name key after the upgrade',
    () async {
      final schema = await verifier.schemaAt(1);
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 2);
      await db.customStatement(
        "INSERT INTO places (id, name, name_key, last_used_at, updated_at) "
        "VALUES ('a', 'Box 1', 'box 1', 1, 1), ('b', 'Box 1', 'box 1', 1, 1)",
      );
      expect(await db.select(db.places).get(), hasLength(2));
      await db.close();
    },
  );
}
