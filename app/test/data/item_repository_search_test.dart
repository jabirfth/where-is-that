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
    expect(found.every((i) => i.placeName == 'Garage shelf'), isTrue);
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
          ),
      ]);
    });

    for (final query in ['t', 'th', 'thi', 'thing num', '99', 'zzz']) {
      final watch = Stopwatch()..start();
      await items.watchSearch(query).first;
      expect(watch.elapsedMilliseconds, lessThan(500), reason: query);
    }
  });
}
