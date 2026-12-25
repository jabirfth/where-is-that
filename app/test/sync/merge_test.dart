import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/merge.dart';
import 'package:whereisthat/sync/snapshot.dart';

/// Merge rules 1 to 3 of specs/004-cloud-sync/data-model.md.
void main() {
  /// Places that are referenced but not given are added, live and old,
  /// unless [knownPlacesOnly].
  Snapshot snap(
    String device, {
    List<PlaceRecord> places = const [],
    List<ItemRecord> items = const [],
    List<SettingRecord> settings = const [],
    bool knownPlacesOnly = false,
  }) {
    final byId = {for (final p in places) p.id: p};
    if (!knownPlacesOnly) {
      final referenced = {
        for (final p in places) ?p.parent,
        for (final i in items) ?i.place,
      };
      for (final id in referenced) {
        byId.putIfAbsent(
          id,
          () => PlaceRecord(
            id: id,
            name: id,
            nameAt: 0,
            parent: null,
            parentAt: 0,
            deleted: false,
            deletedAt: 0,
            lastUsedAt: 0,
          ),
        );
      }
    }
    return Snapshot(
      device: device,
      writtenAt: 0,
      places: byId,
      items: {for (final i in items) i.id: i},
      settings: {for (final s in settings) s.key: s},
    );
  }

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

  group('repairs (rule 4)', () {
    Snapshot merged(List<Snapshot> snapshots) =>
        merge(snapshots, device: 'me', writtenAt: 0);

    test('an item put offline in a place removed on the other phone moves '
        'to the nearest live place above it (FR-012)', () {
      final garage = place(id: 'garage', name: 'Garage');
      final box = place(id: 'box', name: 'Box', parent: 'garage');
      final a = snap(
        'a',
        places: [garage, box.copyWith(deleted: true, deletedAt: 5)],
      );
      final b = snap(
        'b',
        places: [garage, box],
        items: [item(place: 'box', placeAt: 6)],
      );
      for (final order in [
        [a, b],
        [b, a],
      ]) {
        final result = merged(order);
        expect(result.places['box']!.deleted, isTrue);
        expect(result.items['i']!.place, 'garage');
        expect(result.items['i']!.deleted, isFalse);
        expect(result.items['i']!.placeAt, greaterThan(6));
      }
    });

    test('with no live place above, the item gets "No place"', () {
      final a = snap(
        'a',
        places: [place(id: 'box', deleted: true, deletedAt: 5)],
      );
      final b = snap('b', items: [item(place: 'box', placeAt: 6)]);
      expect(merged([a, b]).items['i']!.place, isNull);
    });

    test('an item whose place is unknown gets "No place"', () {
      final result = merged([
        snap(
          'a',
          items: [item(place: 'nowhere', placeAt: 2)],
          knownPlacesOnly: true,
        ),
      ]);
      expect(result.items['i']!.place, isNull);
    });

    test('a place under a removed place moves up', () {
      final a = snap(
        'a',
        places: [
          place(id: 'cellar'),
          place(id: 'shelf', parent: 'cellar', deleted: true, deletedAt: 5),
        ],
      );
      final b = snap(
        'b',
        places: [
          place(id: 'cellar'),
          place(id: 'shelf', parent: 'cellar'),
          place(id: 'box', parent: 'shelf', parentAt: 6),
        ],
      );
      final result = merged([a, b]);
      expect(result.places['box']!.parent, 'cellar');
      expect(result.places['box']!.deleted, isFalse);
    });

    test('places moved into each other end with no loop; the one moved last '
        'goes to the top level', () {
      final base = [place(id: 'x'), place(id: 'y')];
      final a = snap(
        'a',
        places: [
          place(id: 'x', parent: 'y', parentAt: 5),
          base[1],
        ],
      );
      final b = snap(
        'b',
        places: [
          base[0],
          place(id: 'y', parent: 'x', parentAt: 6),
        ],
      );
      for (final order in [
        [a, b],
        [b, a],
      ]) {
        final result = merged(order);
        expect(result.places['y']!.parent, isNull);
        expect(result.places['x']!.parent, 'y');
      }
    });

    test('a loop through a removed place is broken too', () {
      final result = merged([
        snap(
          'a',
          places: [
            place(id: 'x', parent: 'gone', parentAt: 4),
            place(
              id: 'gone',
              parent: 'x',
              parentAt: 3,
              deleted: true,
              deletedAt: 5,
            ),
          ],
        ),
      ]);
      expect(result.places['x']!.parent, isNull);
    });

    test('repairing twice changes nothing', () {
      final a = snap(
        'a',
        places: [
          place(id: 'garage'),
          place(id: 'box', parent: 'garage', deleted: true, deletedAt: 5),
          place(id: 'x', parent: 'y', parentAt: 5),
          place(id: 'y', parent: 'x', parentAt: 6),
        ],
        items: [item(place: 'box', placeAt: 6)],
      );
      final once = merged([a]);
      expect(merged([once]), once);
      expect(merged([once, a]), once);
    });
  });
}
