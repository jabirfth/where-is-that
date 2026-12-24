import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/merge.dart';
import 'package:whereisthat/sync/snapshot.dart';

/// Merge rules 1 to 3 of specs/004-cloud-sync/data-model.md.
void main() {
  Snapshot snap(
    String device, {
    List<PlaceRecord> places = const [],
    List<ItemRecord> items = const [],
    List<SettingRecord> settings = const [],
  }) => Snapshot(
    device: device,
    writtenAt: 0,
    places: {for (final p in places) p.id: p},
    items: {for (final i in items) i.id: i},
    settings: {for (final s in settings) s.key: s},
  );

  ItemRecord item({
    String id = 'i',
    int createdAt = 1,
    String? photo = 'ph',
    String? name = 'Drill',
    int nameAt = 1,
    String? place,
    int placeAt = 1,
    bool deleted = false,
    int deletedAt = 1,
  }) => ItemRecord(
    id: id,
    createdAt: createdAt,
    photo: photo,
    name: name,
    nameAt: nameAt,
    place: place,
    placeAt: placeAt,
    deleted: deleted,
    deletedAt: deletedAt,
  );

  PlaceRecord place({
    String id = 'p',
    String name = 'Box',
    int nameAt = 1,
    String? parent,
    int parentAt = 1,
    bool deleted = false,
    int deletedAt = 1,
    int lastUsedAt = 1,
  }) => PlaceRecord(
    id: id,
    name: name,
    nameAt: nameAt,
    parent: parent,
    parentAt: parentAt,
    deleted: deleted,
    deletedAt: deletedAt,
    lastUsedAt: lastUsedAt,
  );

  ItemRecord mergedItem(List<Snapshot> snapshots, [String id = 'i']) =>
      merge(snapshots, device: 'me', writtenAt: 0).items[id]!;

  PlaceRecord mergedPlace(List<Snapshot> snapshots, [String id = 'p']) =>
      merge(snapshots, device: 'me', writtenAt: 0).places[id]!;

  test('records known on one side only are kept', () {
    final merged = merge(
      [
        snap(
          'a',
          items: [item(id: 'i1')],
          places: [place(id: 'p1')],
        ),
        snap('b', items: [item(id: 'i2')]),
      ],
      device: 'me',
      writtenAt: 5,
    );
    expect(merged.items.keys, unorderedEquals(['i1', 'i2']));
    expect(merged.places.keys, ['p1']);
    expect(merged.device, 'me');
    expect(merged.writtenAt, 5);
  });

  test('the later stamp wins for each detail', () {
    final a = snap('a', items: [item(name: 'Old', nameAt: 2)]);
    final b = snap('b', items: [item(name: 'New', nameAt: 3)]);
    expect(mergedItem([a, b]).name, 'New');
    expect(mergedItem([b, a]).name, 'New');
    expect(mergedItem([a, b]).nameAt, 3);
  });

  test('a rename on one phone and a move on the other both survive', () {
    final a = snap('a', items: [item(name: 'Cordless drill', nameAt: 5)]);
    final b = snap('b', items: [item(place: 'attic', placeAt: 6)]);
    final merged = mergedItem([a, b]);
    expect(merged.name, 'Cordless drill');
    expect(merged.place, 'attic');
    expect(mergedItem([b, a]), merged);
  });

  test('equal stamps are decided by value, the same way everywhere', () {
    final a = snap('a', items: [item(name: 'Apple', nameAt: 4)]);
    final b = snap('b', items: [item(name: 'Banana', nameAt: 4)]);
    final c = snap('c', items: [item(name: null, nameAt: 4)]);
    expect(mergedItem([a, b, c]).name, 'Banana');
    expect(mergedItem([c, b, a]).name, 'Banana');
    final p1 = snap('a', items: [item(place: null, placeAt: 4)]);
    final p2 = snap('b', items: [item(place: 'x', placeAt: 4)]);
    expect(mergedItem([p1, p2]).place, 'x');
    expect(mergedItem([p2, p1]).place, 'x');
  });

  test('a deletion later than every detail wins', () {
    final a = snap('a', items: [item(deleted: true, deletedAt: 9)]);
    final b = snap('b', items: [item(name: 'Renamed', nameAt: 5)]);
    final merged = mergedItem([a, b]);
    expect(merged.deleted, isTrue);
    expect(mergedItem([b, a]), merged);
  });

  test('an edit after the deletion brings the item back with the latest '
      'details', () {
    final a = snap('a', items: [item(deleted: true, deletedAt: 5)]);
    final b = snap('b', items: [item(place: 'attic', placeAt: 7)]);
    final merged = mergedItem([a, b]);
    expect(merged.deleted, isFalse);
    expect(merged.place, 'attic');
    expect(merged.name, 'Drill');
    expect(mergedItem([b, a]), merged);
  });

  test('an undo later than the deletion keeps the item', () {
    final a = snap('a', items: [item(deleted: true, deletedAt: 5)]);
    final b = snap('b', items: [item(deleted: false, deletedAt: 6)]);
    expect(mergedItem([a, b]).deleted, isFalse);
    expect(mergedItem([b, a]).deleted, isFalse);
  });

  test('a purged copy contributes only its deletion', () {
    const purged = ItemRecord.purged(id: 'i', deletedAt: 5);
    final a = snap('a', items: [purged]);
    final older = snap('b', items: [item(name: 'Drill', nameAt: 3)]);
    expect(mergedItem([a, older]).deleted, isTrue);
    expect(mergedItem([a]).isPurged, isTrue);

    final later = snap('b', items: [item(name: 'Drill', nameAt: 8)]);
    final back = mergedItem([a, later]);
    expect(back.deleted, isFalse);
    expect(back.name, 'Drill');
    expect(back.photo, 'ph');
    expect(mergedItem([later, a]), back);
  });

  test('purged on both sides stays purged', () {
    const a = ItemRecord.purged(id: 'i', deletedAt: 5);
    const b = ItemRecord.purged(id: 'i', deletedAt: 6);
    final merged = mergedItem([
      snap('a', items: [a]),
      snap('b', items: [b]),
    ]);
    expect(merged.isPurged, isTrue);
    expect(merged.deletedAt, 6);
  });

  test('createdAt takes the minimum, photo a value that is not null', () {
    final a = snap('a', items: [item(createdAt: 3, photo: null)]);
    final b = snap('b', items: [item(createdAt: 2, photo: 'ph')]);
    final merged = mergedItem([a, b]);
    expect(merged.createdAt, 2);
    expect(merged.photo, 'ph');
    expect(mergedItem([b, a]), merged);
  });

  test('places merge each detail, deletion and last use', () {
    final a = snap(
      'a',
      places: [place(name: 'Shelf', nameAt: 5, lastUsedAt: 9)],
    );
    final b = snap(
      'b',
      places: [place(parent: 'garage', parentAt: 6, lastUsedAt: 4)],
    );
    final merged = mergedPlace([a, b]);
    expect(merged.name, 'Shelf');
    expect(merged.parent, 'garage');
    expect(merged.lastUsedAt, 9);
    expect(mergedPlace([b, a]), merged);

    final removed = snap('c', places: [place(deleted: true, deletedAt: 7)]);
    expect(mergedPlace([a, b, removed]).deleted, isTrue);
    final renamedLater = snap('d', places: [place(name: 'X', nameAt: 8)]);
    expect(mergedPlace([removed, renamedLater]).deleted, isFalse);
  });

  test('settings take the later value', () {
    final merged = merge(
      [
        snap(
          'a',
          settings: [const SettingRecord(key: 'k', value: 'old', at: 1)],
        ),
        snap(
          'b',
          settings: [const SettingRecord(key: 'k', value: 'new', at: 2)],
        ),
      ],
      device: 'me',
      writtenAt: 0,
    );
    expect(merged.settings['k']!.value, 'new');
  });

  test('merging a snapshot with itself changes nothing', () {
    final a = snap(
      'a',
      items: [
        item(id: 'i1', name: 'A', nameAt: 3),
        item(id: 'i2', deleted: true, deletedAt: 4),
      ],
      places: [place(id: 'p1')],
    );
    final once = merge([a], device: 'a', writtenAt: 0);
    expect(merge([once, once], device: 'a', writtenAt: 0), once);
  });
}
