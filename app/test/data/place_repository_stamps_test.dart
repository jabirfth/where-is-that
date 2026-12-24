import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

/// Each action sets only the stamp of the detail it changes
/// (specs/004-cloud-sync/data-model.md).
void main() {
  late AppDatabase db;
  late PlaceRepository places;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    places = PlaceRepository(db, stamps: StampClock(TickingClock().call));
  });

  Future<Place> row(String id) =>
      (db.select(db.places)..where((t) => t.id.equals(id))).getSingle();

  test('create sets every stamp', () async {
    final place = await row((await places.findOrCreate('Garage')).id);
    expect(place.nameAt, place.updatedAt);
    expect(place.parentAt, place.updatedAt);
    expect(place.deletedChangedAt, place.updatedAt);
  });

  test('rename changes only the name stamp', () async {
    final before = await row((await places.findOrCreate('Garage')).id);
    await places.rename(before.id, 'Cellar');
    final after = await row(before.id);
    expect(after.nameAt, greaterThan(before.nameAt));
    expect(after.parentAt, before.parentAt);
    expect(after.deletedChangedAt, before.deletedChangedAt);
    expect(after.updatedAt, after.nameAt);
  });

  test('move changes only the parent stamp', () async {
    final cellar = await places.findOrCreate('Cellar');
    final before = await row((await places.findOrCreate('Shelf')).id);
    await places.move(before.id, cellar.id);
    final after = await row(before.id);
    expect(after.parentAt, greaterThan(before.parentAt));
    expect(after.nameAt, before.nameAt);
    expect(after.deletedChangedAt, before.deletedChangedAt);
  });

  test('remove and undo stamp the deletion and the children moved', () async {
    final garage = await places.findOrCreate('Garage');
    final shelf = await places.findOrCreate('Shelf', parentId: garage.id);
    final beforeGarage = await row(garage.id);
    final beforeShelf = await row(shelf.id);

    final removal = await places.remove(garage.id);
    final removed = await row(garage.id);
    final movedUp = await row(shelf.id);
    expect(
      removed.deletedChangedAt,
      greaterThan(beforeGarage.deletedChangedAt),
    );
    expect(removed.nameAt, beforeGarage.nameAt);
    expect(removed.parentAt, beforeGarage.parentAt);
    expect(movedUp.parentId, isNull);
    expect(movedUp.parentAt, greaterThan(beforeShelf.parentAt));
    expect(movedUp.nameAt, beforeShelf.nameAt);

    await places.undoRemove(removal);
    final back = await row(garage.id);
    final shelfBack = await row(shelf.id);
    expect(back.deletedAt, isNull);
    expect(back.deletedChangedAt, greaterThan(removed.deletedChangedAt));
    expect(shelfBack.parentId, garage.id);
    expect(shelfBack.parentAt, greaterThan(movedUp.parentAt));
  });
}
