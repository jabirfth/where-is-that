import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/snapshot.dart';
import 'package:whereisthat/sync/sync_state.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

void main() {
  late AppDatabase db;
  late StampClock stamps;
  late ItemRepository items;
  late PlaceRepository places;
  late SyncState state;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    stamps = StampClock(TickingClock().call);
    items = ItemRepository(db, MemoryPhotoStore(), stamps: stamps);
    places = PlaceRepository(db, stamps: stamps);
    state = SyncState(db, stamps);
  });

  Future<Item> itemRow(String id) =>
      (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

  group('exportForFile', () {
    test('has no shared settings', () async {
      await SharedSettingsStore(db, stamps).setPhotoBackup(true);
      expect((await state.export('d')).settings, isNotEmpty);
      expect((await state.exportForFile()).settings, isEmpty);
    });

    test('writes a deleted item as a final delete', () async {
      final kept = await items.record(const PickedPhoto('/a.jpg'));
      await items.rename(kept, 'Drill');
      final gone = await items.record(const PickedPhoto('/b.jpg'));
      await items.rename(gone, 'Saw');
      await items.delete(gone);
      final garage = await places.findOrCreate('Garage');
      final old = await places.findOrCreate('Old');
      await places.remove(old.id);

      final snapshot = await state.exportForFile();
      final local = await state.export('d');
      expect(snapshot.items[kept], local.items[kept]);
      expect(
        snapshot.items[gone],
        ItemRecord.purged(
          id: gone,
          deletedAt: (await itemRow(gone)).deletedChangedAt,
        ),
      );
      expect(snapshot.items[gone]!.toJson().keys, isNot(contains('name')));
      // Places travel as in the sync file, removals included.
      expect(snapshot.places[garage.id], local.places[garage.id]);
      expect(snapshot.places[old.id]!.deleted, isTrue);
    });
  });

  group('applyImport', () {
    const place = PlaceRecord(
      id: 'g',
      name: 'Garage',
      nameAt: 5,
      parent: null,
      parentAt: 5,
      deleted: false,
      deletedAt: 5,
      lastUsedAt: 6,
    );
    const ladder = ItemRecord(
      id: 'i1',
      createdAt: 4,
      photo: 'ph1',
      name: 'Ladder',
      nameAt: 8,
      place: 'g',
      placeAt: 8,
      deleted: false,
      deletedAt: 4,
    );
    const rake = ItemRecord(
      id: 'i2',
      createdAt: 4,
      photo: 'ph2',
      name: 'Rake',
      nameAt: 8,
      place: 'g',
      placeAt: 8,
      deleted: false,
      deletedAt: 4,
    );
    const file = Snapshot(
      device: 'export',
      writtenAt: 0,
      places: {'g': place},
      items: {'i1': ladder, 'i2': rake},
    );

    test('applies the records and attaches the photos together', () async {
      await state.applyImport(file, {'ph1': 'ph1.jpg', 'ph2': 'ph2.png'});
      final back = await state.exportForFile();
      expect(back.places, file.places);
      expect(back.items, file.items);
      final row = await itemRow('i1');
      expect(row.photoFile, 'ph1.jpg');
      expect(row.photoIsCopy, isFalse); // ImportRules.photos
      expect((await itemRow('i2')).photoFile, 'ph2.png');
      final view = await items.watchItem('i1').first;
      expect(view!.placePath, ['Garage']);
    });

    test('an item with a local photo file keeps it', () async {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      final before = await itemRow(id);
      final local = await state.export('d');
      await state.applyImport(local, {before.photoId!: 'other.jpg'});
      final after = await itemRow(id);
      expect(after.photoFile, before.photoFile);
      expect(after.photoIsCopy, isFalse);
    });

    test('a fetched copy is not replaced either', () async {
      await state.apply(file);
      await items.attachFetchedPhoto('i1', 'ph1.jpg');
      await state.applyImport(file, {'ph1': 'imported.jpg'});
      final row = await itemRow('i1');
      expect(row.photoFile, 'ph1.jpg');
      expect(row.photoIsCopy, isTrue);
    });

    test('a photo is never attached to a final delete', () async {
      await state.applyImport(
        const Snapshot(
          device: 'export',
          writtenAt: 0,
          places: {},
          items: {'i9': ItemRecord.purged(id: 'i9', deletedAt: 3)},
        ),
        {'ph9': 'ph9.jpg'},
      );
      expect((await itemRow('i9')).photoFile, isNull);
    });

    test('an error inside it changes nothing', () async {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      final before = await state.export('d');
      // Fails while attaching the photos, after the records were written.
      await db.customStatement(
        'CREATE TRIGGER fail_attach BEFORE UPDATE OF photo_file ON items '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await expectLater(
        state.applyImport(file, {'ph1': 'ph1.jpg'}),
        throwsA(anything),
      );
      final after = await state.export('d');
      expect(after.places, before.places);
      expect(after.items, before.items);
      expect(after.items.keys, [id]);
    });

    test('the stamp clock observes the largest imported stamp', () async {
      final far = stamps.next() + 1000000;
      await state.applyImport(
        Snapshot(
          device: 'export',
          writtenAt: 0,
          places: const {},
          items: {
            'i1': ItemRecord(
              id: 'i1',
              createdAt: 4,
              name: 'Later',
              nameAt: far,
              placeAt: 4,
              deleted: false,
              deletedAt: 4,
            ),
          },
        ),
        const {},
      );
      expect(stamps.next(), greaterThan(far)); // ImportRules.stamps
    });
  });
}
