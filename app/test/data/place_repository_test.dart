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

  group('rename', () {
    test('changes the name, key and time', () async {
      final box = await places.findOrCreate('Box 3');
      final before = await stored(box.id);

      await places.rename(box.id, '  Winter clothes ');

      final after = await stored(box.id);
      expect(after.name, 'Winter clothes');
      expect(after.nameKey, 'winter clothes');
      expect(after.updatedAt, greaterThan(before.updatedAt));
    });

    test('is refused when a live sibling has the same key', () async {
      final garage = await places.findOrCreate('Garage');
      await places.findOrCreate('Box 1', parentId: garage.id);
      final other = await places.findOrCreate('Box 2', parentId: garage.id);

      await expectLater(
        places.rename(other.id, ' BOX-1'),
        throwsA(isA<PlaceNameTaken>()),
      );
      expect((await stored(other.id)).name, 'Box 2');
    });

    test(
      'is allowed when only the case changes, or in another place',
      () async {
        final garage = await places.findOrCreate('Garage');
        final box = await places.findOrCreate('box 1', parentId: garage.id);
        await places.findOrCreate('Box 7');

        await places.rename(box.id, 'Box 1');
        expect((await stored(box.id)).name, 'Box 1');
        await places.rename(box.id, 'Box 7');
        expect((await stored(box.id)).name, 'Box 7');
      },
    );

    test('refuses an empty name', () async {
      final box = await places.findOrCreate('Box 3');
      await expectLater(places.rename(box.id, '  '), throwsArgumentError);
    });
  });

  group('move a place', () {
    test('puts it inside another place, or at the top level', () async {
      final garage = await places.findOrCreate('Garage');
      final cellar = await places.findOrCreate('Cellar');
      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);
      await places.findOrCreate('Box 3', parentId: shelf.id);

      await places.move(shelf.id, cellar.id);
      final tree = await places.watchTree().first;
      expect(tree.path(tree.children(shelf.id).single.id), [
        'Cellar',
        'Shelf 2',
        'Box 3',
      ]);

      await places.move(shelf.id, null);
      expect((await stored(shelf.id)).parentId, isNull);
    });

    test('refuses itself or a place below it', () async {
      final garage = await places.findOrCreate('Garage');
      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);

      await expectLater(places.move(garage.id, garage.id), throwsArgumentError);
      await expectLater(places.move(garage.id, shelf.id), throwsArgumentError);
      expect((await stored(garage.id)).parentId, isNull);
    });

    test('refuses a destination with a sibling of the same name', () async {
      final garage = await places.findOrCreate('Garage');
      final cellar = await places.findOrCreate('Cellar');
      await places.findOrCreate('Box 1', parentId: cellar.id);
      final box = await places.findOrCreate('Box 1', parentId: garage.id);

      await expectLater(
        places.move(box.id, cellar.id),
        throwsA(isA<PlaceNameTaken>()),
      );
      expect((await stored(box.id)).parentId, garage.id);
    });

    test('refuses a removed destination', () async {
      final garage = await places.findOrCreate('Garage');
      final cellar = await places.findOrCreate('Cellar');
      await places.remove(cellar.id);

      await expectLater(places.move(garage.id, cellar.id), throwsArgumentError);
    });
  });

  group('remove', () {
    /// Garage › Cellar › (Shelf, items a and b); item c in Garage.
    Future<({String garage, String cellar, String shelf, List<String> ids})>
    sample() async {
      final garage = await places.findOrCreate('Garage');
      final cellar = await places.findOrCreate('Cellar', parentId: garage.id);
      final shelf = await places.findOrCreate('Shelf', parentId: cellar.id);
      final ids = <String>[];
      for (final target in [cellar.id, cellar.id, garage.id]) {
        final id = await items.record(const PickedPhoto('/a.jpg'));
        await items.move(id, target);
        ids.add(id);
      }
      return (garage: garage.id, cellar: cellar.id, shelf: shelf.id, ids: ids);
    }

    Future<String?> placeOf(String itemId) async =>
        (await items.watchItem(itemId).first)!.placeId;

    test('hides the place and moves its contents up one level', () async {
      final s = await sample();
      final itemBefore = (await items.watchItem(s.ids[0]).first)!;

      final removal = await places.remove(s.cellar);

      expect((await stored(s.cellar)).deletedAt, isNotNull);
      expect((await stored(s.shelf)).parentId, s.garage);
      expect(await placeOf(s.ids[0]), s.garage);
      expect(await placeOf(s.ids[1]), s.garage);
      expect(await placeOf(s.ids[2]), s.garage);
      final itemAfter = (await items.watchItem(s.ids[0]).first)!;
      expect(itemAfter.updatedAt.isAfter(itemBefore.updatedAt), isTrue);
      expect(removal.placeId, s.cellar);
      expect(removal.movedPlaceIds, [s.shelf]);
      expect(removal.movedItemIds, unorderedEquals(s.ids.take(2)));
      final tree = await places.watchTree().first;
      expect(tree[s.cellar], isNull);
    });

    test('a top-level place leaves top-level places and items with no '
        'place', () async {
      final s = await sample();

      await places.remove(s.garage);

      expect((await stored(s.cellar)).parentId, isNull);
      expect(await placeOf(s.ids[2]), isNull);
    });

    test('undo puts everything back', () async {
      final s = await sample();
      final removal = await places.remove(s.cellar);

      await places.undoRemove(removal);

      expect((await stored(s.cellar)).deletedAt, isNull);
      expect((await stored(s.shelf)).parentId, s.cellar);
      expect(await placeOf(s.ids[0]), s.cellar);
      expect(await placeOf(s.ids[1]), s.cellar);
      expect(await placeOf(s.ids[2]), s.garage, reason: 'was never inside');
    });

    test('undo leaves alone what was moved again meanwhile', () async {
      final s = await sample();
      final attic = await places.findOrCreate('Attic');
      final removal = await places.remove(s.cellar);
      await items.move(s.ids[0], attic.id);

      await places.undoRemove(removal);

      expect(await placeOf(s.ids[0]), attic.id);
      expect(await placeOf(s.ids[1]), s.cellar);
    });

    test('stays in the table as a deletion marker', () async {
      final s = await sample();
      await places.remove(s.cellar);
      final tree = await places.watchTree().first;
      expect(tree[s.cellar], isNull);
      expect((await stored(s.cellar)).deletedAt, isNotNull);
    });

    test('may leave two siblings with the same name', () async {
      final garage = await places.findOrCreate('Garage');
      final box = await places.findOrCreate('Box 1', parentId: garage.id);
      final top = await places.findOrCreate('Box 1');

      await places.remove(garage.id);

      final tree = await places.watchTree().first;
      expect(
        tree.children(null).map((p) => p.id),
        unorderedEquals([box.id, top.id]),
      );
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

  test('SC-004: renaming, moving and removing a place holding 200 items '
      'shows the new paths within 1 s', () async {
    final garage = await places.findOrCreate('Garage');
    final cellar = await places.findOrCreate('Cellar');
    final box = await places.findOrCreate('Box 3', parentId: garage.id);
    await db.batch((batch) {
      batch.insertAll(db.items, [
        for (var i = 0; i < 200; i++)
          ItemsCompanion.insert(
            id: 'item$i',
            placeId: Value(box.id),
            photoFile: Value('p$i.jpg'),
            createdAt: i,
            updatedAt: i,
            nameAt: i,
            placeAt: i,
            deletedChangedAt: i,
          ),
      ]);
    });
    final recent = items.watchRecent();
    await recent.first;

    Future<void> within1s(
      Future<void> Function() change,
      List<String> path,
    ) async {
      final watch = Stopwatch()..start();
      await change();
      await recent.firstWhere(
        (list) => list.every((i) => _sameList(i.placePath, path)),
      );
      expect(watch.elapsedMilliseconds, lessThan(1000), reason: '$path');
    }

    await within1s(() => places.rename(box.id, 'Winter'), ['Garage', 'Winter']);
    await within1s(() => places.move(box.id, cellar.id), ['Cellar', 'Winter']);
    await within1s(() => places.remove(box.id), ['Cellar']);
  });
}

bool _sameList(List<String> a, List<String> b) =>
    a.length == b.length &&
    [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((same) => same);
