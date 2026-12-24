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
  late ItemRepository items;
  late PlaceRepository places;

  setUp(() {
    db = testDatabase();
    final clock = TickingClock();
    items = ItemRepository(db, MemoryPhotoStore(), now: clock.call);
    places = PlaceRepository(db, now: clock.call);
  });

  tearDown(() => db.close());

  Future<String> add(String? name, {String? place}) async {
    final id = await items.record(const PickedPhoto('/a.jpg'));
    if (name != null) await items.rename(id, name);
    if (place != null) {
      await items.move(id, (await places.findOrCreate(place)).id);
    }
    return id;
  }

  Future<List<String?>> namesFound(String query) async =>
      (await items.watchSearch(query).first).map((i) => i.name).toList();

  test('matches the start of any word of the name', () async {
    await add('Screwdriver set');
    await add('Box of screws');
    await add('Descriptions');

    expect(
      await namesFound('scre'),
      unorderedEquals(['Screwdriver set', 'Box of screws']),
    );
    expect(await namesFound('set'), ['Screwdriver set']);
    expect(await namesFound('crew'), isEmpty, reason: 'not a word start');
  });

  test('ignores accents and case in both directions', () async {
    await add('Décorations de Noël');

    expect(await namesFound('decor'), ['Décorations de Noël']);
    expect(await namesFound('DÉCOR'), ['Décorations de Noël']);
    expect(await namesFound('noel'), ['Décorations de Noël']);
  });

  test('matches the place name', () async {
    await add('Drill', place: 'Garage shelf');
    await add(null, place: 'Garage shelf');
    await add('Garden hose', place: 'Shed');

    final found = await items.watchSearch('garage').first;
    expect(found.map((i) => i.name), unorderedEquals(['Drill', null]));
    expect(found.map((i) => i.placePath), everyElement(['Garage shelf']));
  });

  group('nested places', () {
    Future<String> placeAt(List<String> path) async {
      String? parent;
      for (final name in path) {
        parent = (await places.findOrCreate(name, parentId: parent)).id;
      }
      return parent!;
    }

    Future<String> addIn(String name, List<String> path) async {
      final id = await add(name);
      await items.move(id, await placeAt(path));
      return id;
    }

    test('placePath lists the names from the top level down', () async {
      // Recorded first: with no place used yet, it has none.
      final none = await add('Loose');
      final id = await addIn('Scarf', ['Garage', 'Shelf 2', 'Box 3']);

      expect((await items.watchItem(id).first)!.placePath, [
        'Garage',
        'Shelf 2',
        'Box 3',
      ]);
      expect((await items.watchItem(none).first)!.placePath, isEmpty);
      final recent = await items.watchRecent().first;
      expect(recent.firstWhere((i) => i.id == id).placePath, hasLength(3));
    });

    test('a search matches any place of the path', () async {
      await addIn('Scarf', ['Garage', 'Shelf 2', 'Box 3']);
      await addIn('Drill', ['Garage']);
      await addIn('Hat', ['Attic']);

      expect(await namesFound('garage'), unorderedEquals(['Scarf', 'Drill']));
      expect(await namesFound('shelf'), ['Scarf']);
      expect(await namesFound('box 3'), ['Scarf']);
    });

    test('every word is needed, from the name or any place', () async {
      await addIn('Scarf', ['Garage', 'Shelf 2', 'Box 3']);
      await addIn('Scarf', ['Attic']);

      expect(await namesFound('scarf garage'), ['Scarf']);
      expect(await namesFound('garage box'), ['Scarf']);
      expect(await namesFound('scarf cellar'), isEmpty);
    });

    test('renaming a place updates the recent and search results', () async {
      final id = await addIn('Scarf', ['Garage', 'Box 3']);
      final box = (await items.watchItem(id).first)!.placeId!;
      final recent = items.watchRecent();
      final search = items.watchSearch('winter');
      expect(await search.first, isEmpty);

      await (db.update(db.places)..where((t) => t.id.equals(box))).write(
        const PlacesCompanion(
          name: Value('Winter clothes'),
          nameKey: Value('winter clothes'),
        ),
      );

      final updated = await recent.firstWhere(
        (list) => list.single.placePath.last == 'Winter clothes',
      );
      expect(updated.single.placePath, ['Garage', 'Winter clothes']);
      expect(
        (await search.firstWhere((list) => list.isNotEmpty)).single.id,
        id,
      );
    });
  });

  test('every word must match the name or the place', () async {
    await add('Drill', place: 'Garage shelf');
    await add('Drill bits', place: 'Cellar');

    expect(await namesFound('drill garage'), ['Drill']);
    expect(await namesFound('drill bits'), ['Drill bits']);
    expect(await namesFound('drill attic'), isEmpty);
  });

  test('symbols in the query neither break nor widen the search', () async {
    await add('50% box');
    await add('Box 500');

    expect(await namesFound('50%'), unorderedEquals(['50% box', 'Box 500']));
    expect(await namesFound('%'), hasLength(2), reason: 'empty query: recent');
    expect(await namesFound('_'), hasLength(2));
    expect(await namesFound("o'"), isEmpty);
  });

  test('newest first, and no deleted items', () async {
    final old = await add('Lamp one');
    await add('Lamp two');
    final deleted = await add('Lamp three');
    await items.rename(old, 'Lamp one again');
    await (db.update(db.items)..where((t) => t.id.equals(deleted))).write(
      const ItemsCompanion(deletedAt: Value(1)),
    );

    expect(await namesFound('lamp'), ['Lamp one again', 'Lamp two']);
  });

  test('an empty query gives the recent items', () async {
    await add('One');
    await add('Two');
    expect(await namesFound('  '), ['Two', 'One']);
  });

  test('searches all items, beyond the 50 recent ones', () async {
    final first = await add('Needle');
    for (var i = 0; i < 60; i++) {
      await add('Thread $i');
    }
    final found = await items.watchSearch('needle').first;
    expect(found.single.id, first);
  });

  test('answers in under 0.5 s with 1,000 items', () async {
    await db.batch((batch) {
      batch.insertAll(db.items, [
        for (var i = 0; i < 1000; i++)
          ItemsCompanion.insert(
            id: 'item$i',
            name: Value('Thing number $i'),
            nameKey: Value('thing number $i'),
            photoFile: Value('p$i.jpg'),
            createdAt: i,
            updatedAt: i,
            nameAt: i,
            placeAt: i,
            deletedChangedAt: i,
          ),
      ]);
    });

    for (final query in ['t', 'th', 'thi', 'thing num', '99', 'zzz']) {
      final watch = Stopwatch()..start();
      await items.watchSearch(query).first;
      expect(watch.elapsedMilliseconds, lessThan(500), reason: query);
    }
  });

  group('watchInPlace', () {
    test('gives the live items directly in the place, newest first', () async {
      final garage = await places.findOrCreate('Garage');
      final shelf = await places.findOrCreate('Shelf', parentId: garage.id);
      final drill = await add('Drill');
      await items.move(drill, garage.id);
      final saw = await add('Saw');
      await items.move(saw, garage.id);
      final nail = await add('Nail');
      await items.move(nail, shelf.id);
      final gone = await add('Gone');
      await items.move(gone, garage.id);
      await items.delete(gone);

      final inGarage = await items.watchInPlace(garage.id).first;
      expect(inGarage.map((i) => i.name), ['Saw', 'Drill']);
      expect(inGarage.first.placePath, ['Garage']);
    });

    test('emits again when an item is moved out', () async {
      final garage = await places.findOrCreate('Garage');
      final attic = await places.findOrCreate('Attic');
      final drill = await add('Drill');
      await items.move(drill, garage.id);
      final stream = items.watchInPlace(garage.id);
      expect(await stream.first, hasLength(1));

      await items.move(drill, attic.id);

      expect(await stream.firstWhere((list) => list.isEmpty), isEmpty);
    });
  });

  test('SC-005: answers in under 0.5 s with 1,000 items in places nested 5 '
      'deep', () async {
    // 5 branches of 5 levels; items spread over the deepest places.
    final deepest = <String>[];
    for (var b = 0; b < 5; b++) {
      String? parent;
      for (var level = 0; level < 5; level++) {
        parent = (await places.findOrCreate(
          'Room $b level $level',
          parentId: parent,
        )).id;
      }
      deepest.add(parent!);
    }
    await db.batch((batch) {
      batch.insertAll(db.items, [
        for (var i = 0; i < 1000; i++)
          ItemsCompanion.insert(
            id: 'item$i',
            name: Value('Thing number $i'),
            nameKey: Value('thing number $i'),
            placeId: Value(deepest[i % 5]),
            photoFile: Value('p$i.jpg'),
            createdAt: i,
            updatedAt: i,
            nameAt: i,
            placeAt: i,
            deletedChangedAt: i,
          ),
      ]);
    });

    for (final query in ['t', 'room', 'room 3 level 0', 'thing 99', 'zzz']) {
      final watch = Stopwatch()..start();
      await items.watchSearch(query).first;
      expect(watch.elapsedMilliseconds, lessThan(500), reason: query);
    }
    // Every item of branch 3, plus others whose number starts with 3.
    final found = await items.watchSearch('room 3 level 0').first;
    expect(
      found.where((i) => i.placePath.first == 'Room 3 level 0'),
      hasLength(200),
    );
  });
}
