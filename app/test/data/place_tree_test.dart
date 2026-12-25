import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/place_tree.dart';
import 'package:whereisthat/data/search_key.dart';

Place place(String id, String name, {String? parent, int? deletedAt}) => Place(
  id: id,
  name: name,
  nameKey: searchKey(name),
  parentId: parent,
  lastUsedAt: 0,
  updatedAt: 0,
  nameAt: 0,
  parentAt: 0,
  deletedChangedAt: 0,
  deletedAt: deletedAt,
);

void main() {
  final garage = place('g', 'Garage');
  final shelf = place('s', 'Shelf 2', parent: 'g');
  final box = place('b', 'Box 3', parent: 's');
  final attic = place('a', 'Attic');
  final atticBox = place('ab', 'Box 1', parent: 'a');
  final removed = place('r', 'Old cupboard', parent: 'g', deletedAt: 5);
  final tree = PlaceTree([box, attic, garage, shelf, atticBox, removed]);

  group('path', () {
    test('lists names from the top level down', () {
      expect(tree.path('b'), ['Garage', 'Shelf 2', 'Box 3']);
      expect(tree.path('g'), ['Garage']);
    });

    test('is empty for no place, an unknown place or a removed place', () {
      expect(tree.path(null), isEmpty);
      expect(tree.path('nope'), isEmpty);
      expect(tree.path('r'), isEmpty);
    });

    test('pathKeys gives the search key of each name', () {
      expect(tree.pathKeys('b'), ['garage', 'shelf 2', 'box 3']);
    });
  });

  group('children', () {
    test('of null are the top-level places, sorted by name key', () {
      expect(tree.children(null).map((p) => p.id), ['a', 'g']);
    });

    test('of a place are the live places directly inside it', () {
      expect(tree.children('g').map((p) => p.id), ['s']);
      expect(tree.children('b'), isEmpty);
    });

    test('a place whose parent is removed counts as top-level', () {
      final orphan = PlaceTree([
        place('r', 'Gone', deletedAt: 1),
        place('o', 'Orphan', parent: 'r'),
      ]);
      expect(orphan.children(null).map((p) => p.id), ['o']);
      expect(orphan.path('o'), ['Orphan']);
    });
  });

  group('contains', () {
    test('is true for the place itself and every place below it', () {
      expect(tree.contains('g', 'g'), isTrue);
      expect(tree.contains('g', 's'), isTrue);
      expect(tree.contains('g', 'b'), isTrue);
    });

    test('is false for places above or beside it', () {
      expect(tree.contains('b', 'g'), isFalse);
      expect(tree.contains('a', 'b'), isFalse);
    });
  });

  test('live places are listed and looked up by id', () {
    expect(tree['s']?.name, 'Shelf 2');
    expect(tree['r'], isNull);
    expect(tree.places, hasLength(5));
  });

  group('a stored cycle', () {
    // Sync could produce one; the app itself refuses to make one.
    final looped = PlaceTree([
      place('x', 'X', parent: 'y'),
      place('y', 'Y', parent: 'x'),
      place('z', 'Z', parent: 'x'),
    ]);

    test('does not loop: each place of the cycle is top-level', () {
      expect(looped.path('x'), ['X']);
      expect(looped.path('y'), ['Y']);
      expect(looped.path('z'), ['X', 'Z']);
      expect(looped.children(null).map((p) => p.id), ['x', 'y']);
      expect(looped.contains('x', 'y'), isFalse);
      expect(looped.contains('x', 'z'), isTrue);
    });
  });
}
