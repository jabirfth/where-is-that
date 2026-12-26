import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'names.dart';
import 'place_tree.dart';
import 'search_key.dart';
import 'stamp_clock.dart';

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

/// A rename or move was refused: a place with this name is already in the
/// destination.
class PlaceNameTaken implements Exception {
  const PlaceNameTaken(this.name, this.existing);

  final String name;
  final Place existing;

  @override
  String toString() => 'PlaceNameTaken($name)';
}

/// What a removal changed, so that it can be undone.
class PlaceRemoval {
  const PlaceRemoval({
    required this.placeId,
    required this.parentId,
    required this.movedPlaceIds,
    required this.movedItemIds,
  });

  final String placeId;

  /// Where the contents went; null for the top level.
  final String? parentId;
  final List<String> movedPlaceIds;
  final List<String> movedItemIds;
}

class PlaceRepository {
  PlaceRepository(this._db, {DateTime Function()? now, StampClock? stamps})
    : _stamps = stamps ?? StampClock(now ?? DateTime.now);

  final AppDatabase _db;
  final StampClock _stamps;

  int _millis() => _stamps.next();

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
        nameAt: now,
        parentAt: now,
        deletedChangedAt: now,
      );
      await _db.into(_db.places).insert(place);
      return place;
    });
  }

  /// Renames a live place. Throws [PlaceNameTaken] when a live sibling has
  /// the same key, and [ArgumentError] when [name] has nothing to search.
  Future<void> rename(String id, String name) async {
    final (cleaned, key) = _checkedName(name);
    await _db.transaction(() async {
      final place = await _liveOrThrow(id);
      final clash = await _liveSibling(place.parentId, key, exceptId: id);
      if (clash != null) throw PlaceNameTaken(cleaned, clash);
      final now = _millis();
      await (_db.update(_db.places)..where((t) => t.id.equals(id))).write(
        PlacesCompanion(
          name: Value(cleaned),
          nameKey: Value(key),
          nameAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
  }

  /// Puts a live place, with everything inside it, into [parentId], or at
  /// the top level when null. Throws [ArgumentError] when [parentId] is the
  /// place, a place below it or not live, and [PlaceNameTaken] when the
  /// destination already holds a place with the same key.
  Future<void> move(String id, String? parentId) => _db.transaction(() async {
    final place = await _liveOrThrow(id);
    if (parentId == place.parentId) return;
    if (parentId != null) {
      await _liveOrThrow(parentId);
      final tree = PlaceTree(await _db.select(_db.places).get());
      if (tree.contains(id, parentId)) {
        throw ArgumentError.value(parentId, 'parentId', 'is inside the place');
      }
    }
    final clash = await _liveSibling(parentId, place.nameKey, exceptId: id);
    if (clash != null) throw PlaceNameTaken(place.name, clash);
    final now = _millis();
    await (_db.update(_db.places)..where((t) => t.id.equals(id))).write(
      PlacesCompanion(
        parentId: Value(parentId),
        parentAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  });

  /// Hides a live place at once and moves its places and items up one
  /// level. The row stays as a deletion marker.
  Future<PlaceRemoval> remove(String id) => _db.transaction(() async {
    final place = await _liveOrThrow(id);
    final now = _millis();
    final children = await (_db.select(
      _db.places,
    )..where((t) => t.parentId.equals(id) & t.deletedAt.isNull())).get();
    final contents = await (_db.select(
      _db.items,
    )..where((t) => t.placeId.equals(id) & t.deletedAt.isNull())).get();
    await (_db.update(_db.places)..where((t) => t.parentId.equals(id))).write(
      PlacesCompanion(
        parentId: Value(place.parentId),
        parentAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    await (_db.update(_db.items)..where((t) => t.placeId.equals(id))).write(
      ItemsCompanion(
        placeId: Value(place.parentId),
        placeAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    await (_db.update(_db.places)..where((t) => t.id.equals(id))).write(
      PlacesCompanion(
        deletedAt: Value(now),
        deletedChangedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    return PlaceRemoval(
      placeId: id,
      parentId: place.parentId,
      movedPlaceIds: [for (final p in children) p.id],
      movedItemIds: [for (final i in contents) i.id],
    );
  });

  /// Brings a removed place back with the places and items it held, unless
  /// they were moved elsewhere meanwhile.
  Future<void> undoRemove(PlaceRemoval removal) => _db.transaction(() async {
    final now = _millis();
    await (_db.update(
      _db.places,
    )..where((t) => t.id.equals(removal.placeId))).write(
      PlacesCompanion(
        deletedAt: const Value(null),
        deletedChangedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    Expression<bool> stillAt(GeneratedColumn<String> column) =>
        removal.parentId == null
        ? column.isNull()
        : column.equals(removal.parentId!);
    await (_db.update(
          _db.places,
        )..where((t) => t.id.isIn(removal.movedPlaceIds) & stillAt(t.parentId)))
        .write(
          PlacesCompanion(
            parentId: Value(removal.placeId),
            parentAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await (_db.update(_db.items)
          ..where((t) => t.id.isIn(removal.movedItemIds) & stillAt(t.placeId)))
        .write(
          ItemsCompanion(
            placeId: Value(removal.placeId),
            placeAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  Future<Place> _liveOrThrow(String id) async =>
      await _live(id) ??
      (throw ArgumentError.value(id, 'id', 'is not a live place'));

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
