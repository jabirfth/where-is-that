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
  late MemoryPhotoStore photos;
  late StampClock stamps;
  late ItemRepository items;
  late PlaceRepository places;
  late SyncState state;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    photos = MemoryPhotoStore();
    stamps = StampClock(TickingClock().call);
    items = ItemRepository(db, photos, stamps: stamps);
    places = PlaceRepository(db, stamps: stamps);
    state = SyncState(db, stamps);
  });

  Future<Item> itemRow(String id) =>
      (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

  group('shared settings', () {
    test('export carries them, with their stamp', () async {
      expect((await state.export('dev1')).settings, isEmpty);
      await SharedSettingsStore(db, stamps).setPhotoBackup(true);
      final row = await db.select(db.sharedSettings).getSingle();
      final snapshot = await state.export('dev1');
      expect(snapshot.settings, {
        'photoBackup': SettingRecord(
          key: 'photoBackup',
          value: 'on',
          at: row.at,
        ),
      });
    });

    test(
      'apply writes the merged ones and moves the clock past them',
      () async {
        final far = stamps.next() + 1000000;
        final local = await state.export('dev1');
        await state.apply(
          Snapshot(
            device: 'dev1',
            writtenAt: local.writtenAt,
            places: local.places,
            items: local.items,
            settings: {
              'photoBackup': SettingRecord(
                key: 'photoBackup',
                value: 'on',
                at: far,
              ),
            },
          ),
        );
        expect(await SharedSettingsStore(db, stamps).photoBackup(), isTrue);
        expect(stamps.next(), greaterThan(far));
      },
    );
  });

  group('export', () {
    test('reads every place, item and deletion', () async {
      final garage = await places.findOrCreate('Garage');
      final box = await places.findOrCreate('Box', parentId: garage.id);
      final kept = await items.record(const PickedPhoto('/a.jpg'));
      await items.rename(kept, 'Drill');
      await items.move(kept, box.id);
      final gone = await items.record(const PickedPhoto('/b.jpg'));
      await items.delete(gone);
      final purged = await items.record(const PickedPhoto('/c.jpg'));
      await items.delete(purged);
      await items.finishDelete(purged);
      await places.remove(garage.id);

      final snapshot = await state.export('dev1');
      expect(snapshot.device, 'dev1');
      expect(snapshot.places.keys, unorderedEquals([garage.id, box.id]));
      expect(snapshot.places[garage.id]!.deleted, isTrue);
      expect(snapshot.places[box.id]!.parent, isNull);

      final row = await itemRow(kept);
      final record = snapshot.items[kept]!;
      expect(record.name, 'Drill');
      expect(record.place, box.id);
      expect(record.nameAt, row.nameAt);
      expect(record.placeAt, row.placeAt);
      expect(record.photo, row.photoId);
      expect(record.createdAt, row.createdAt);
      expect(record.deleted, isFalse);

      expect(snapshot.items[gone]!.deleted, isTrue);
      expect(snapshot.items[gone]!.isPurged, isFalse);
      expect(snapshot.items[purged]!.isPurged, isTrue);
      expect(
        snapshot.items[purged]!.deletedAt,
        (await itemRow(purged)).deletedChangedAt,
      );
    });
  });

  group('apply', () {
    test('a snapshot from another phone gives the same export here', () async {
      const remote = Snapshot(
        device: 'other',
        writtenAt: 10,
        places: {
          'g': PlaceRecord(
            id: 'g',
            name: 'Garage',
            nameAt: 5,
            parent: null,
            parentAt: 5,
            deleted: false,
            deletedAt: 5,
            lastUsedAt: 6,
          ),
          's': PlaceRecord(
            id: 's',
            name: 'Shelf 2',
            nameAt: 7,
            parent: 'g',
            parentAt: 7,
            deleted: false,
            deletedAt: 7,
            lastUsedAt: 7,
          ),
          'old': PlaceRecord(
            id: 'old',
            name: 'Old',
            nameAt: 2,
            parent: null,
            parentAt: 2,
            deleted: true,
            deletedAt: 3,
            lastUsedAt: 2,
          ),
        },
        items: {
          'i1': ItemRecord(
            id: 'i1',
            createdAt: 4,
            photo: 'ph1',
            name: 'Ladder',
            nameAt: 8,
            place: 's',
            placeAt: 8,
            deleted: false,
            deletedAt: 4,
          ),
          'i2': ItemRecord.purged(id: 'i2', deletedAt: 9),
        },
      );
      await state.apply(remote);
      final back = await state.export('other');
      expect(back.places, remote.places);
      expect(back.items, remote.items);

      final row = await itemRow('i1');
      expect(row.photoFile, isNull);
      expect(row.nameKey, 'ladder');
      expect(row.updatedAt, 8);
      final view = await items.watchItem('i1').first;
      expect(view!.placePath, ['Garage', 'Shelf 2']);
      expect(view.photoFile, isNull);
    });

    test('keeps local photo files and fills in remote changes', () async {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      final before = await itemRow(id);
      final local = await state.export('me');
      final changed = Snapshot(
        device: 'me',
        writtenAt: 0,
        places: local.places,
        items: {
          id: ItemRecord(
            id: id,
            createdAt: before.createdAt,
            photo: before.photoId,
            name: 'From the other phone',
            nameAt: before.nameAt + 1000,
            place: null,
            placeAt: before.placeAt,
            deleted: false,
            deletedAt: before.deletedChangedAt,
          ),
        },
      );
      await state.apply(changed);
      final after = await itemRow(id);
      expect(after.photoFile, before.photoFile);
      expect(after.name, 'From the other phone');
      expect(photos.saved, contains(before.photoFile));
    });

    test(
      'a remote deletion hides the item; purging is left to clean-up',
      () async {
        final id = await items.record(const PickedPhoto('/a.jpg'));
        final before = await itemRow(id);
        await state.apply(
          Snapshot(
            device: 'x',
            writtenAt: 0,
            places: const {},
            items: {
              id: ItemRecord.purged(id: id, deletedAt: before.updatedAt + 5),
            },
          ),
        );
        final after = await itemRow(id);
        expect(after.deletedAt, isNotNull);
        expect(after.deletedChangedAt, before.updatedAt + 5);
        expect(after.purged, isFalse);
        expect(after.photoFile, before.photoFile);
        expect(await items.watchRecent().first, isEmpty);
      },
    );

    test(
      'an item purged here comes back when edited later elsewhere',
      () async {
        final id = await items.record(const PickedPhoto('/a.jpg'));
        await items.delete(id);
        await items.finishDelete(id);
        final purged = await itemRow(id);
        await state.apply(
          Snapshot(
            device: 'x',
            writtenAt: 0,
            places: const {},
            items: {
              id: ItemRecord(
                id: id,
                createdAt: purged.createdAt,
                photo: 'ph',
                name: 'Back',
                nameAt: purged.deletedChangedAt + 10,
                place: null,
                placeAt: purged.placeAt,
                deleted: false,
                deletedAt: purged.deletedChangedAt,
              ),
            },
          ),
        );
        final back = await itemRow(id);
        expect(back.deletedAt, isNull);
        expect(back.purged, isFalse);
        expect(back.name, 'Back');
        expect(back.photoFile, isNull);
      },
    );

    test('names too long or blank are made valid, not refused', () async {
      await state.apply(
        const Snapshot(
          device: 'x',
          writtenAt: 0,
          places: {
            'p': PlaceRecord(
              id: 'p',
              name: '   ',
              nameAt: 1,
              parent: 'missing',
              parentAt: 1,
              deleted: false,
              deletedAt: 1,
              lastUsedAt: 1,
            ),
          },
          items: {
            'i': ItemRecord(
              id: 'i',
              createdAt: 1,
              name:
                  'Long name that goes on and on and on and on and on and on '
                  'and on and on and on and on and on and on and on and on',
              nameAt: 1,
              place: 'missing',
              placeAt: 1,
              deleted: false,
              deletedAt: 1,
            ),
          },
        ),
      );
      final place = await (db.select(db.places)).getSingle();
      expect(place.name, '?');
      expect(place.parentId, isNull);
      final item = await itemRow('i');
      expect(item.name!.length, lessThanOrEqualTo(100));
      expect(item.placeId, isNull);
    });

    test('moves the stamp clock past every stamp received', () async {
      final far = DateTime.utc(2030).millisecondsSinceEpoch;
      await state.apply(
        Snapshot(
          device: 'x',
          writtenAt: 0,
          places: {
            'p': PlaceRecord(
              id: 'p',
              name: 'P',
              nameAt: far,
              parent: null,
              parentAt: 1,
              deleted: false,
              deletedAt: 1,
              lastUsedAt: 1,
            ),
          },
          items: const {},
        ),
      );
      expect(stamps.next(), greaterThan(far));
    });

    test('a failure part-way changes nothing', () async {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      final before = await db.select(db.items).get();
      final bad = Snapshot(
        device: 'x',
        writtenAt: 0,
        places: const {},
        items: {
          id: ItemRecord(
            id: id,
            createdAt: 1,
            name: 'Changed',
            nameAt: 1 << 50,
            placeAt: 1,
            deleted: false,
            deletedAt: 1,
          ),
          // Refused by the trigger below.
          'i2': ItemRecord(
            id: 'i2',
            createdAt: 1,
            name: 'Boom',
            nameAt: 1,
            placeAt: 1,
            deleted: false,
            deletedAt: 1,
          ),
        },
      );
      await db.customStatement(
        "CREATE TEMP TRIGGER boom BEFORE INSERT ON items WHEN NEW.id = 'i2' "
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      );
      await expectLater(state.apply(bad), throwsA(anything));
      expect(await db.select(db.items).get(), before);
    });
  });
}
