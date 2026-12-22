import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'names.dart';
import 'place_tree.dart';
import 'search_key.dart';

/// A place as the lists show it, with its path.
class PlaceView {
  const PlaceView({
    required this.id,
    required this.name,
    required this.path,
    required this.hasChildren,
  });

  final String id;
  final String name;

  /// Names from the top-level place down to this one.
  final List<String> path;
  final bool hasChildren;
}

class PlaceRepository {
  PlaceRepository(this._db, {required this._now});

  final AppDatabase _db;
  final DateTime Function() _now;

  int _millis() => _now().toUtc().millisecondsSinceEpoch;

  /// All live places, the latest used first.
  Stream<List<Place>> watchPlaces() =>
      (_db.select(_db.places)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([
              (t) => OrderingTerm.desc(t.lastUsedAt),
              (t) => OrderingTerm.asc(t.nameKey),
            ]))
          .watch();

  /// The live places and their nesting; emits again on every change.
  Stream<PlaceTree> watchTree() => (_db.select(
    _db.places,
  )..where((t) => t.deletedAt.isNull())).watch().map(PlaceTree.new);

  /// The [limit] live places used last, with their paths.
  Stream<List<PlaceView>> watchRecent({int limit = 5}) =>
      watchTree().map((tree) {
        final sorted = tree.places.toList()
          ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
        return [
          for (final place in sorted.take(limit))
            PlaceView(
              id: place.id,
              name: place.name,
              path: tree.path(place.id),
              hasChildren: tree.children(place.id).isNotEmpty,
            ),
        ];
      });

  /// Returns the live place inside [parentId] (top level when null) whose
  /// search key matches [name], or creates it there.
  ///
  /// Throws [ArgumentError] when [name] has no letter or digit, or when
  /// [parentId] is not a live place.
  Future<Place> findOrCreate(String name, {String? parentId}) async {
    final (cleaned, key) = _checkedName(name);
    return _db.transaction(() async {
      if (parentId != null && await _live(parentId) == null) {
        throw ArgumentError.value(parentId, 'parentId', 'is not a live place');
      }
      final existing = await _liveSibling(parentId, key);
      if (existing != null) return existing;
      final now = _millis();
      final place = Place(
        id: const Uuid().v4(),
        name: cleaned,
        nameKey: key,
        parentId: parentId,
        lastUsedAt: now,
        updatedAt: now,
      );
      await _db.into(_db.places).insert(place);
      return place;
    });
  }

  /// The cleaned name and its key; throws [ArgumentError] when there is
  /// nothing to search.
  (String, String) _checkedName(String name) {
    final cleaned = cleanName(name);
    final key = searchKey(cleaned ?? '');
    if (cleaned == null || key.isEmpty) {
      throw ArgumentError.value(name, 'name', 'has no letter or digit');
    }
    return (cleaned, key);
  }

  Future<Place?> _live(String id) => (_db.select(
    _db.places,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  /// A live place inside [parentId] with [key], other than [exceptId].
  /// A removal may have left two; the first is enough.
  Future<Place?> _liveSibling(
    String? parentId,
    String key, {
    String? exceptId,
  }) async {
    final query = _db.select(_db.places)
      ..where((t) {
        var condition =
            t.nameKey.equals(key) &
            t.deletedAt.isNull() &
            (parentId == null
                ? t.parentId.isNull()
                : t.parentId.equals(parentId));
        if (exceptId != null) {
          condition = condition & t.id.equals(exceptId).not();
        }
        return condition;
      })
      ..limit(1);
    return query.getSingleOrNull();
  }
}
