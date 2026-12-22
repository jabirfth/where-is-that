import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

void main() {
  late AppDatabase db;
  late TickingClock clock;
  late PlaceRepository places;
  late ItemRepository items;

  setUp(() {
    db = testDatabase();
    clock = TickingClock();
    places = PlaceRepository(db, now: clock.call);
    items = ItemRepository(db, MemoryPhotoStore(), now: clock.call);
  });

  tearDown(() => db.close());

  Future<Place> stored(String id) =>
      (db.select(db.places)..where((t) => t.id.equals(id))).getSingle();

  group('findOrCreate', () {
    test('creates a place with a trimmed name and its key', () async {
      final place = await places.findOrCreate('  Attic box 3 ');

      expect(place.name, 'Attic box 3');
      expect(place.nameKey, 'attic box 3');
      expect((await stored(place.id)).name, 'Attic box 3');
    });

    test('returns the existing place for the same key', () async {
      final first = await places.findOrCreate('Attic box 3');
      final second = await places.findOrCreate(' attic BOX-3 ');
      final third = await places.findOrCreate('Âttic box 3');

      expect(second.id, first.id);
      expect(third.id, first.id);
      expect(second.name, 'Attic box 3', reason: 'first spelling is kept');
      expect(await db.select(db.places).get(), hasLength(1));
    });

    test('keeps at most 100 characters', () async {
      final place = await places.findOrCreate('a' * 120);
      expect(place.name, 'a' * 100);
    });

    test('refuses a name with nothing to search', () async {
      await expectLater(places.findOrCreate('   '), throwsArgumentError);
      await expectLater(places.findOrCreate('--'), throwsArgumentError);
    });
  });

  test('watchPlaces lists the latest used first', () async {
    final cellar = await places.findOrCreate('Cellar');
    final garage = await places.findOrCreate('Garage');
    final attic = await places.findOrCreate('Attic');
    final id = await items.record(const PickedPhoto('/a.jpg'));
    await items.move(id, cellar.id);

    final listed = await places.watchPlaces().first;
    expect(listed.map((p) => p.id), [cellar.id, attic.id, garage.id]);
  });

  group('places inside places', () {
    test('findOrCreate with a parent creates the place inside it', () async {
      final garage = await places.findOrCreate('Garage');
      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);

      expect(shelf.parentId, garage.id);
      expect((await stored(shelf.id)).parentId, garage.id);
    });

    test('the same name under the same parent gives the same place', () async {
      final garage = await places.findOrCreate('Garage');
      final first = await places.findOrCreate('Box 1', parentId: garage.id);
      final second = await places.findOrCreate(' box 1', parentId: garage.id);

      expect(second.id, first.id);
    });

    test('the same name under other parents gives distinct places', () async {
      final garage = await places.findOrCreate('Garage');
      final attic = await places.findOrCreate('Attic');
      final inGarage = await places.findOrCreate('Box 1', parentId: garage.id);
      final inAttic = await places.findOrCreate('Box 1', parentId: attic.id);
      final topLevel = await places.findOrCreate('Box 1');

      expect({inGarage.id, inAttic.id, topLevel.id}, hasLength(3));
    });

    test('a removed or unknown parent is refused', () async {
      final garage = await places.findOrCreate('Garage');
      await (db.update(db.places)..where((t) => t.id.equals(garage.id))).write(
        const PlacesCompanion(deletedAt: Value(1)),
      );

      await expectLater(
        places.findOrCreate('Shelf', parentId: garage.id),
        throwsArgumentError,
      );
      await expectLater(
        places.findOrCreate('Shelf', parentId: 'nope'),
        throwsArgumentError,
      );
    });

    test('watchTree emits the nesting and again after a change', () async {
      final garage = await places.findOrCreate('Garage');
      final trees = places.watchTree();
      final first = await trees.first;
      expect(first.children(null).map((p) => p.id), [garage.id]);

      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);
      final next = await trees.firstWhere((t) => t[shelf.id] != null);
      expect(next.path(shelf.id), ['Garage', 'Shelf 2']);
    });
  });

  group('removed places', () {
    Future<void> markRemoved(String id) =>
        (db.update(db.places)..where((t) => t.id.equals(id))).write(
          const PlacesCompanion(deletedAt: Value(1)),
        );

    test('are not listed', () async {
      final cellar = await places.findOrCreate('Cellar');
      final garage = await places.findOrCreate('Garage');
      await markRemoved(cellar.id);

      final listed = await places.watchPlaces().first;
      expect(listed.map((p) => p.id), [garage.id]);
    });

    test('are not returned for the same name; a new place is made', () async {
      final cellar = await places.findOrCreate('Cellar');
      await markRemoved(cellar.id);

      final again = await places.findOrCreate('cellar');
      expect(again.id, isNot(cellar.id));
    });
  });

  test('move changes the place, the item time and the place use', () async {
    final cellar = await places.findOrCreate('Cellar');
    await places.findOrCreate('Garage'); // the item is recorded there
    final id = await items.record(const PickedPhoto('/a.jpg'));
    final before = (await items.watchItem(id).first)!;
    final cellarBefore = await stored(cellar.id);

    await items.move(id, cellar.id);

    final after = (await items.watchItem(id).first)!;
    expect(after.placeId, cellar.id);
    expect(after.placePath, ['Cellar']);
    expect(after.updatedAt.isAfter(before.updatedAt), isTrue);
    expect(
      (await stored(cellar.id)).lastUsedAt,
      greaterThan(cellarBefore.lastUsedAt),
    );
  });

  group('watchRecent', () {
    test('gives live places, latest used first, with paths', () async {
      final garage = await places.findOrCreate('Garage');
      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);
      final attic = await places.findOrCreate('Attic');
      final id = await items.record(const PickedPhoto('/a.jpg'));
      await items.move(id, shelf.id);

      final recent = await places.watchRecent().first;
      expect(recent.map((p) => p.id), [shelf.id, attic.id, garage.id]);
      expect(recent.first.path, ['Garage', 'Shelf 2']);
      expect(recent.first.name, 'Shelf 2');
      expect(recent.first.hasChildren, isFalse);
      expect(recent.last.hasChildren, isTrue);
    });

    test('keeps at most the limit', () async {
      for (var i = 0; i < 7; i++) {
        await places.findOrCreate('Room $i');
      }
      expect(await places.watchRecent().first, hasLength(5));
      expect(await places.watchRecent(limit: 2).first, hasLength(2));
    });
  });

  test('moving an item to its own place writes nothing', () async {
    final cellar = await places.findOrCreate('Cellar');
    final id = await items.record(const PickedPhoto('/a.jpg'));
    final before = (await items.watchItem(id).first)!;
    final cellarBefore = await stored(cellar.id);

    await items.move(id, cellar.id);

    final after = (await items.watchItem(id).first)!;
    expect(after.updatedAt, before.updatedAt);
    expect((await stored(cellar.id)).lastUsedAt, cellarBefore.lastUsedAt);
  });

  test('the next item goes to the place an item was moved to', () async {
    final cellar = await places.findOrCreate('Cellar');
    await places.findOrCreate('Garage');
    final first = await items.record(const PickedPhoto('/a.jpg'));
    await items.move(first, cellar.id);

    final second = await items.record(const PickedPhoto('/b.jpg'));

    expect((await items.watchItem(second).first)!.placeId, cellar.id);
  });
}
