import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

void main() {
  late AppDatabase db;
  late MemoryPhotoStore photos;
  late ItemRepository items;
  late PlaceRepository places;
  late Place garage;
  late Place attic;

  /// Items a and b in Garage, c in Attic, d with no place.
  late Map<String, String> ids;

  setUp(() async {
    db = testDatabase();
    photos = MemoryPhotoStore();
    final clock = TickingClock();
    items = ItemRepository(db, photos, now: clock.call);
    places = PlaceRepository(db, now: clock.call);
    ids = {'d': await items.record(const PickedPhoto('/d.jpg'))};
    garage = await places.findOrCreate('Garage');
    attic = await places.findOrCreate('Attic');
    for (final (name, place) in [('a', garage), ('b', garage), ('c', attic)]) {
      final id = await items.record(const PickedPhoto('/x.jpg'));
      await items.move(id, place.id);
      ids[name] = id;
    }
  });

  tearDown(() => db.close());

  Future<Item> stored(String name) =>
      (db.select(db.items)..where((t) => t.id.equals(ids[name]!))).getSingle();

  Future<Place> storedPlace(String id) =>
      (db.select(db.places)..where((t) => t.id.equals(id))).getSingle();

  group('moveMany', () {
    test(
      'moves every item, with a new time, and marks the place used',
      () async {
        final box = await places.findOrCreate('Box');
        final boxBefore = await storedPlace(box.id);
        final before = await stored('a');

        await items.moveMany({ids['a']!, ids['c']!, ids['d']!}, box.id);

        for (final name in ['a', 'c', 'd']) {
          expect((await stored(name)).placeId, box.id, reason: name);
        }
        expect((await stored('b')).placeId, garage.id);
        expect((await stored('a')).updatedAt, greaterThan(before.updatedAt));
        expect(
          (await storedPlace(box.id)).lastUsedAt,
          greaterThan(boxBefore.lastUsedAt),
        );
      },
    );

    test('leaves out the items already in the place', () async {
      final b = await stored('b');

      final move = await items.moveMany({
        ids['a']!,
        ids['b']!,
        ids['c']!,
      }, garage.id);

      expect(move.previousPlaces.keys, [ids['c']]);
      expect((await stored('b')).updatedAt, b.updatedAt);
    });

    test('undo puts each item back where it was, even with no place', () async {
      final box = await places.findOrCreate('Box');
      final move = await items.moveMany({
        ids['a']!,
        ids['c']!,
        ids['d']!,
      }, box.id);

      await items.undoMoveMany(move);

      expect((await stored('a')).placeId, garage.id);
      expect((await stored('c')).placeId, attic.id);
      expect((await stored('d')).placeId, isNull);
    });

    test('undo leaves alone an item moved again meanwhile', () async {
      final box = await places.findOrCreate('Box');
      final move = await items.moveMany({ids['a']!, ids['c']!}, box.id);
      await items.move(ids['a']!, attic.id);

      await items.undoMoveMany(move);

      expect((await stored('a')).placeId, attic.id);
      expect((await stored('c')).placeId, attic.id);
    });

    test('the next new item goes to the place they were moved to', () async {
      final box = await places.findOrCreate('Box');
      await items.moveMany({ids['a']!}, box.id);
      await places.findOrCreate('Later'); // used more recently than Box

      await items.moveMany({ids['b']!}, box.id);
      final next = await items.record(const PickedPhoto('/n.jpg'));

      expect((await stored('a')).placeId, box.id);
      expect((await items.watchItem(next).first)!.placeId, box.id);
    });
  });

  group('deleteMany', () {
    test('hides all items at once and keeps their photos', () async {
      await items.deleteMany({ids['a']!, ids['c']!});

      expect(await items.watchItem(ids['a']!).first, isNull);
      expect(await items.watchItem(ids['c']!).first, isNull);
      expect(await items.watchItem(ids['b']!).first, isNotNull);
      expect(photos.saved, hasLength(4));
    });

    test('undo brings them all back with name, place and photo', () async {
      await items.rename(ids['a']!, 'Drill');
      await items.deleteMany({ids['a']!, ids['c']!});

      await items.undoDeleteMany({ids['a']!, ids['c']!});

      final a = (await items.watchItem(ids['a']!).first)!;
      expect(a.name, 'Drill');
      expect(a.placeId, garage.id);
      expect((await items.watchItem(ids['c']!).first)!.placeId, attic.id);
    });

    test('finishing each delete removes the photos for good', () async {
      final photoA = (await stored('a')).photoFile!;
      await items.deleteMany({ids['a']!, ids['c']!});

      for (final name in ['a', 'c']) {
        await items.finishDelete(ids[name]!);
      }

      expect(photos.saved, isNot(contains(photoA)));
      expect(photos.saved, hasLength(2));
      expect((await stored('a')).placeId, isNull);
    });

    test(
      'clean-up at start finishes a group delete left by a closed app',
      () async {
        await items.deleteMany({ids['a']!, ids['c']!});

        await items.cleanUp();

        expect(photos.saved, hasLength(2));
        expect((await stored('c')).photoFile, isNull);
      },
    );
  });
}
