import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/photo_store.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

void main() {
  const photo = PickedPhoto('/camera/a.jpg');

  late AppDatabase db;
  late MemoryPhotoStore photos;
  late TickingClock clock;
  late ItemRepository items;

  setUp(() {
    db = testDatabase();
    photos = MemoryPhotoStore();
    clock = TickingClock();
    items = ItemRepository(db, photos, now: clock.call);
  });

  tearDown(() => db.close());

  Future<Place> addPlace(String name, {required int lastUsedAt}) async {
    final place = Place(
      id: 'place-$name',
      name: name,
      nameKey: name.toLowerCase(),
      lastUsedAt: lastUsedAt,
      updatedAt: lastUsedAt,
      nameAt: lastUsedAt,
      parentAt: lastUsedAt,
      deletedChangedAt: lastUsedAt,
    );
    await db.into(db.places).insert(place);
    return place;
  }

  group('record', () {
    test('stores the item with its photo and no name', () async {
      final id = await items.record(photo);

      final item = await items.watchItem(id).first;
      expect(item, isNotNull);
      expect(item!.name, isNull);
      expect(item.photoFile, isIn(photos.saved));
      expect(item.placeId, isNull, reason: 'first item has no place');
    });

    test('uses the place with the latest use and marks it used', () async {
      await addPlace('Cellar', lastUsedAt: 100);
      final garage = await addPlace('Garage shelf', lastUsedAt: 200);

      final id = await items.record(photo);

      final item = (await items.watchItem(id).first)!;
      expect(item.placeId, garage.id);
      expect(item.placePath, ['Garage shelf']);
      final stored = await (db.select(
        db.places,
      )..where((t) => t.id.equals(garage.id))).getSingle();
      expect(stored.lastUsedAt, greaterThan(200));
    });

    test('records nothing when the photo cannot be stored', () async {
      photos.fail = true;

      await expectLater(items.record(photo), throwsA(isA<RecordFailure>()));

      expect(await db.select(db.items).get(), isEmpty);
      expect(photos.saved, isEmpty);
    });
  });

  group('rename', () {
    late String id;
    setUp(() async => id = await items.record(photo));

    Future<Item> stored() =>
        (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

    test('trims the name and updates its search key and time', () async {
      final before = await stored();

      await items.rename(id, '  Décorations de Noël ');

      final after = await stored();
      expect(after.name, 'Décorations de Noël');
      expect(after.nameKey, 'decorations de noel');
      expect(after.updatedAt, greaterThan(before.updatedAt));
    });

    test('stores no name for empty or blank text', () async {
      await items.rename(id, 'Keys');
      await items.rename(id, '   ');
      expect((await stored()).name, isNull);
      expect((await stored()).nameKey, '');

      await items.rename(id, 'Keys');
      await items.rename(id, null);
      expect((await stored()).name, isNull);
    });

    test('keeps at most 100 characters', () async {
      await items.rename(id, '${'é' * 99}xyz');
      expect((await stored()).name, '${'é' * 99}x');
    });
  });

  test('recent items are newest first and exclude deleted ones', () async {
    final first = await items.record(photo);
    final second = await items.record(photo);
    final third = await items.record(photo);
    await items.rename(first, 'Changed last');
    await (db.update(db.items)..where((t) => t.id.equals(second))).write(
      const ItemsCompanion(deletedAt: Value(1)),
    );

    final recent = await items.watchRecent().first;
    expect(recent.map((i) => i.id), [first, third]);
  });

  test('recent items stop at 50', () async {
    for (var i = 0; i < 55; i++) {
      await items.record(photo);
    }
    expect(await items.watchRecent().first, hasLength(50));
  });

  test('three items survive closing and reopening the database', () async {
    final dir = Directory.systemTemp.createTempSync('db_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'where_is_that.sqlite'));

    var fileDb = AppDatabase(NativeDatabase(file));
    var repo = ItemRepository(fileDb, photos, now: clock.call);
    final ids = [for (var i = 0; i < 3; i++) await repo.record(photo)];
    await repo.rename(ids[1], 'Spare keys');
    await fileDb.close();

    fileDb = AppDatabase(NativeDatabase(file));
    addTearDown(fileDb.close);
    repo = ItemRepository(fileDb, photos, now: clock.call);
    final recent = await repo.watchRecent().first;
    expect(recent.map((i) => i.id), unorderedEquals(ids));
    expect(recent.firstWhere((i) => i.id == ids[1]).name, 'Spare keys');
    expect(recent.every((i) => photos.saved.contains(i.photoFile)), isTrue);
  });

  group('after the last-used place is removed', () {
    late PlaceRepository places;
    setUp(() => places = PlaceRepository(db, now: clock.call));

    Future<String?> placeOfNewItem() async {
      final id = await items.record(photo);
      return (await items.watchItem(id).first)!.placeId;
    }

    test('a new item goes to the place that contained it', () async {
      final garage = await places.findOrCreate('Garage');
      final box = await places.findOrCreate('Box', parentId: garage.id);
      await places.findOrCreate('Attic');
      final first = await items.record(photo);
      await items.move(first, box.id);

      await places.remove(box.id);

      expect(await placeOfNewItem(), garage.id);
    });

    test('a removed top-level place leaves new items with no place', () async {
      await places.findOrCreate('Attic');
      final garage = await places.findOrCreate('Garage');
      final first = await items.record(photo);
      await items.move(first, garage.id);

      await places.remove(garage.id);

      expect(await placeOfNewItem(), isNull);
    });

    test('several removed levels are followed up', () async {
      final house = await places.findOrCreate('House');
      final garage = await places.findOrCreate('Garage', parentId: house.id);
      final box = await places.findOrCreate('Box', parentId: garage.id);
      final first = await items.record(photo);
      await items.move(first, box.id);

      await places.remove(box.id);
      await places.remove(garage.id);

      expect(await placeOfNewItem(), house.id);
    });

    test('after an undo, the place is used again', () async {
      final garage = await places.findOrCreate('Garage');
      final box = await places.findOrCreate('Box', parentId: garage.id);
      final first = await items.record(photo);
      await items.move(first, box.id);

      await places.undoRemove(await places.remove(box.id));

      expect(await placeOfNewItem(), box.id);
    });
  });
}
