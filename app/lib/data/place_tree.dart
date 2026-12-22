import 'database.dart';

/// The live places and how they nest, built from one read of the table.
///
/// A place counts as top-level when it has no parent, when its parent is
/// not live, or when it is part of a cycle (which only a sync merge could
/// make). So every path is finite and every place is reachable from the top.
class PlaceTree {
  PlaceTree(Iterable<Place> places) {
    for (final place in places) {
      if (place.deletedAt == null) _byId[place.id] = place;
    }
    for (final place in _byId.values) {
      final parent = _inCycle(place) ? null : _byId[place.parentId]?.id;
      _parentOf[place.id] = parent;
      _children.putIfAbsent(parent, () => []).add(place);
    }
    for (final list in _children.values) {
      list.sort((a, b) {
        final byKey = a.nameKey.compareTo(b.nameKey);
        return byKey != 0 ? byKey : a.id.compareTo(b.id);
      });
    }
  }

  final _byId = <String, Place>{};
  final _parentOf = <String, String?>{};
  final _children = <String?, List<Place>>{};

  /// Every live place.
  Iterable<Place> get places => _byId.values;

  /// The live place with this id, or null.
  Place? operator [](String? id) => _byId[id];

  /// The places from the top level down to [id]; empty when [id] is null,
  /// unknown or removed.
  List<Place> chain(String? id) {
    final chain = <Place>[];
    var current = _byId[id];
    while (current != null) {
      chain.add(current);
      current = _byId[_parentOf[current.id]];
    }
    return chain.reversed.toList();
  }

  /// Names from the top-level place down to [id].
  List<String> path(String? id) => [for (final p in chain(id)) p.name];

  /// Search keys of [path].
  List<String> pathKeys(String? id) => [for (final p in chain(id)) p.nameKey];

  /// The live places directly inside [id]; the top-level places when [id] is
  /// null. Sorted by name key.
  List<Place> children(String? id) => List.unmodifiable(_children[id] ?? []);

  /// True when [id] is [ancestorId] or a place below it.
  bool contains(String ancestorId, String id) =>
      chain(id).any((p) => p.id == ancestorId);

  bool _inCycle(Place place) {
    final seen = <String>{};
    var current = _byId[place.parentId];
    while (current != null && seen.add(current.id)) {
      if (current.id == place.id) return true;
      current = _byId[current.parentId];
    }
    return false;
  }
}
