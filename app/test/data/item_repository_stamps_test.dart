import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

/// Each action sets only the stamp of the detail it changes
/// (specs/004-cloud-sync/data-model.md).
void main() {
  late AppDatabase db;
  late MemoryPhotoStore photos;
  late StampClock stamps;
  late ItemRepository items;
  late PlaceRepository places;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    photos = MemoryPhotoStore();
    stamps = StampClock(TickingClock().call);
    items = ItemRepository(db, photos, stamps: stamps);
    places = PlaceRepository(db, stamps: stamps);
  });

  Future<Item> row(String id) =>
      (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

  Future<String> recorded() => items.record(const PickedPhoto('/x.jpg'));

  test('record sets every stamp and the photo id', () async {
    final id = await recorded();
    final item = await row(id);
    expect(item.photoId, 'photo0');
    expect(item.nameAt, item.createdAt);
    expect(item.placeAt, item.createdAt);
    expect(item.deletedChangedAt, item.createdAt);
    expect(item.updatedAt, item.createdAt);
    expect(item.purged, isFalse);
  });

  test('rename changes only the name stamp', () async {
    final before = await row(await recorded());
    await items.rename(before.id, 'Drill');
    final after = await row(before.id);
    expect(after.nameAt, greaterThan(before.nameAt));
    expect(after.placeAt, before.placeAt);
    expect(after.deletedChangedAt, before.deletedChangedAt);
    expect(after.updatedAt, after.nameAt);
  });

  test('move, group move and its undo change only the place stamp', () async {
    final garage = await places.findOrCreate('Garage');
    final attic = await places.findOrCreate('Attic');
    final before = await row(await recorded());

    await items.move(before.id, garage.id);
    final moved = await row(before.id);
    expect(moved.placeAt, greaterThan(before.placeAt));
    expect(moved.nameAt, before.nameAt);
    expect(moved.deletedChangedAt, before.deletedChangedAt);

    final group = await items.moveMany({before.id}, attic.id);
    final groupMoved = await row(before.id);
    expect(groupMoved.placeAt, greaterThan(moved.placeAt));

    await items.undoMoveMany(group);
    final undone = await row(before.id);
    expect(undone.placeId, garage.id);
    expect(undone.placeAt, greaterThan(groupMoved.placeAt));
    expect(undone.nameAt, before.nameAt);
    expect(undone.updatedAt, undone.placeAt);
  });

  test(
    'delete, group delete and undo change only the deletion stamp',
    () async {
      final before = await row(await recorded());
      await items.delete(before.id);
      final deleted = await row(before.id);
      expect(deleted.deletedChangedAt, greaterThan(before.deletedChangedAt));
      expect(deleted.nameAt, before.nameAt);
      expect(deleted.placeAt, before.placeAt);

      await items.undoDelete(before.id);
      final back = await row(before.id);
      expect(back.deletedAt, isNull);
      expect(back.deletedChangedAt, greaterThan(deleted.deletedChangedAt));

      await items.deleteMany({before.id});
      final groupDeleted = await row(before.id);
      expect(groupDeleted.deletedChangedAt, greaterThan(back.deletedChangedAt));
      await items.undoDeleteMany({before.id});
      final groupBack = await row(before.id);
      expect(groupBack.deletedAt, isNull);
      expect(
        groupBack.deletedChangedAt,
        greaterThan(groupDeleted.deletedChangedAt),
      );
      expect(groupBack.updatedAt, groupBack.deletedChangedAt);
    },
  );

  test('finishDelete purges without changing a detail stamp', () async {
    final id = await recorded();
    await items.delete(id);
    final deleted = await row(id);
    await items.finishDelete(id);
    final purged = await row(id);
    expect(purged.purged, isTrue);
    expect(purged.photoFile, isNull);
    expect(purged.nameAt, deleted.nameAt);
    expect(purged.placeAt, deleted.placeAt);
    expect(purged.deletedChangedAt, deleted.deletedChangedAt);

    await items.undoDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
  });

  test('an item without a photo file can be deleted and undone', () async {
    final id = await recorded();
    await (db.update(db.items)..where((t) => t.id.equals(id))).write(
      const ItemsCompanion(photoFile: Value(null)),
    );
    await items.delete(id);
    await items.undoDelete(id);
    expect((await row(id)).deletedAt, isNull);
    await items.deleteMany({id});
    await items.undoDeleteMany({id});
    expect((await row(id)).deletedAt, isNull);
  });

  test('removing a place stamps the items it moves up', () async {
    final garage = await places.findOrCreate('Garage');
    final box = await places.findOrCreate('Box', parentId: garage.id);
    final id = await recorded();
    await items.move(id, box.id);
    final before = await row(id);
    final removal = await places.remove(box.id);
    final movedUp = await row(id);
    expect(movedUp.placeId, garage.id);
    expect(movedUp.placeAt, greaterThan(before.placeAt));
    expect(movedUp.nameAt, before.nameAt);

    await places.undoRemove(removal);
    final back = await row(id);
    expect(back.placeId, box.id);
    expect(back.placeAt, greaterThan(movedUp.placeAt));
  });
}
