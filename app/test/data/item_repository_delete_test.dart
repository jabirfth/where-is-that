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
  late String id;

  setUp(() async {
    db = testDatabase();
    photos = MemoryPhotoStore();
    final clock = TickingClock();
    items = ItemRepository(db, photos, now: clock.call);
    places = PlaceRepository(db, now: clock.call);
    id = await items.record(const PickedPhoto('/a.jpg'));
    await items.rename(id, 'Spare keys');
    await items.move(id, (await places.findOrCreate('Drawer')).id);
  });

  tearDown(() => db.close());

  Future<Item> stored() =>
      (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

  test('delete hides the item at once but keeps its photo', () async {
    final photoFile = (await stored()).photoFile!;

    await items.delete(id);

    expect(await items.watchItem(id).first, isNull);
    expect(await items.watchRecent().first, isEmpty);
    expect(await items.watchSearch('spare').first, isEmpty);
    expect((await stored()).deletedAt, isNotNull);
    expect(photos.saved, contains(photoFile));
  });

  test('undo brings back the photo, name and place', () async {
    await items.delete(id);
    await items.undoDelete(id);

    final item = (await items.watchItem(id).first)!;
    expect(item.name, 'Spare keys');
    expect(item.placePath, ['Drawer']);
    expect(item.photoFile, isIn(photos.saved));
  });

  test('finishing removes the photo and clears the record', () async {
    await items.delete(id);
    await items.finishDelete(id);

    final row = await stored();
    expect(row.deletedAt, isNotNull, reason: 'kept as a marker for sync');
    expect(row.name, isNull);
    expect(row.nameKey, '');
    expect(row.placeId, isNull);
    expect(row.photoFile, isNull);
    expect(photos.saved, isEmpty);
  });

  test('finishing an item that was brought back does nothing', () async {
    await items.delete(id);
    await items.undoDelete(id);
    await items.finishDelete(id);

    expect((await items.watchItem(id).first)!.name, 'Spare keys');
    expect(photos.saved, hasLength(1));
  });

  test('undo after finishing does not bring the item back', () async {
    await items.delete(id);
    await items.finishDelete(id);
    await items.undoDelete(id);

    expect(await items.watchItem(id).first, isNull);
  });

  test('clean-up finishes deletes left by a closed app', () async {
    await items.delete(id);

    await items.cleanUp();

    expect((await stored()).photoFile, isNull);
    expect(photos.saved, isEmpty);
  });

  test('clean-up removes photos that belong to no item', () async {
    final kept = (await stored()).photoFile!;
    photos.saved.add('orphan.jpg');

    await items.cleanUp();

    expect(photos.saved, {kept});
    expect((await items.watchItem(id).first)!.name, 'Spare keys');
  });
}
