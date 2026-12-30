import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'names.dart';
import 'photo_source.dart';
import 'photo_store.dart';
import 'place_tree.dart';
import 'search_key.dart';
import 'stamp_clock.dart';

/// An item as the screens show it, with the path of its place.
class ItemView {
  const ItemView({
    required this.id,
    required this.name,
    required this.placeId,
    required this.placePath,
    required this.photoFile,
    required this.updatedAt,
  });

  final String id;
  final String? name;
  final String? placeId;

  /// Names from the top-level place down to the item's place; empty when
  /// it has no place.
  final List<String> placePath;

  /// Null when the photo is not on this phone, such as an item recorded
  /// on another phone: screens show a placeholder.
  final String? photoFile;
  final DateTime updatedAt;
}

/// What a group move changed, so that it can be undone.
class GroupMove {
  const GroupMove({required this.placeId, required this.previousPlaces});

  /// Where the items were moved.
  final String placeId;

  /// Each moved item and the place it had before (null for none).
  final Map<String, String?> previousPlaces;
}

class ItemRepository {
  ItemRepository(
    this._db,
    this._photos, {
    DateTime Function()? now,
    StampClock? stamps,
  }) : _now = now ?? DateTime.now,
       _stamps = stamps ?? StampClock(now ?? DateTime.now);

  static const recentLimit = 50;

  final AppDatabase _db;
  final PhotoStore _photos;
  final StampClock _stamps;
  final DateTime Function() _now;

  int _millis() => _stamps.next();

  /// Copies the photo, then records the item in the last-used place.
  /// Throws [RecordFailure] and leaves nothing behind on error.
  Future<String> record(PickedPhoto photo) async {
    final photoFile = await _photos.save(photo.path);
    try {
      return await _db.transaction(() async {
        final now = _millis();
        final lastPlace = await _placeForNewItems();
        final id = const Uuid().v4();
        await _db
            .into(_db.items)
            .insert(
              ItemsCompanion.insert(
                id: id,
                placeId: Value(lastPlace?.id),
                photoFile: Value(photoFile),
                photoId: Value(photoIdOf(photoFile)),
                createdAt: now,
                updatedAt: now,
                nameAt: now,
                placeAt: now,
                deletedChangedAt: now,
              ),
            );
        if (lastPlace != null) await _markPlaceUsed(lastPlace.id, now);
        return id;
      });
    } on Object catch (error) {
      await _photos.remove(photoFile);
      throw RecordFailure(error);
    }
  }

  /// The place used last; if it was removed, the nearest live place that
  /// contained it, or none.
  Future<Place?> _placeForNewItems() async {
    var place =
        await (_db.select(_db.places)
              ..orderBy([(t) => OrderingTerm.desc(t.lastUsedAt)])
              ..limit(1))
            .getSingleOrNull();
    final seen = <String>{};
    while (place != null && place.deletedAt != null && seen.add(place.id)) {
      final parentId = place.parentId;
      if (parentId == null) return null;
      place = await (_db.select(
        _db.places,
      )..where((t) => t.id.equals(parentId))).getSingleOrNull();
    }
    return place?.deletedAt == null ? place : null;
  }

  /// Sets the name; blank text removes it.
  Future<void> rename(String id, String? name) async {
    final cleaned = cleanName(name);
    final now = _millis();
    await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
      ItemsCompanion(
        name: Value(cleaned),
        nameKey: Value(searchKey(cleaned ?? '')),
        nameAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  /// Puts the item in another place, which becomes the last used. Does
  /// nothing when the item is already there.
  Future<void> move(String id, String placeId) => _db.transaction(() async {
    final now = _millis();
    final changed =
        await (_db.update(_db.items)..where(
              (t) =>
                  t.id.equals(id) &
                  (t.placeId.isNull() | t.placeId.equals(placeId).not()),
            ))
            .write(
              ItemsCompanion(
                placeId: Value(placeId),
                placeAt: Value(now),
                updatedAt: Value(now),
              ),
            );
    if (changed > 0) await _markPlaceUsed(placeId, now);
  });

  /// Puts every item of [ids] in [placeId] in one step; the place becomes
  /// the last used. Items already there are left out.
  Future<GroupMove> moveMany(Set<String> ids, String placeId) =>
      _db.transaction(() async {
        final now = _millis();
        final moving =
            await (_db.select(_db.items)..where(
                  (t) =>
                      t.id.isIn(ids) &
                      t.deletedAt.isNull() &
                      (t.placeId.isNull() | t.placeId.equals(placeId).not()),
                ))
                .get();
        if (moving.isNotEmpty) {
          await (_db.update(
            _db.items,
          )..where((t) => t.id.isIn([for (final i in moving) i.id]))).write(
            ItemsCompanion(
              placeId: Value(placeId),
              placeAt: Value(now),
              updatedAt: Value(now),
            ),
          );
        }
        await _markPlaceUsed(placeId, now);
        return GroupMove(
          placeId: placeId,
          previousPlaces: {for (final item in moving) item.id: item.placeId},
        );
      });

  /// Puts each item of [move] back in its previous place, unless it was
  /// moved elsewhere meanwhile.
  Future<void> undoMoveMany(GroupMove move) => _db.transaction(() async {
    final now = _millis();
    for (final MapEntry(key: id, value: previous)
        in move.previousPlaces.entries) {
      await (_db.update(
        _db.items,
      )..where((t) => t.id.equals(id) & t.placeId.equals(move.placeId))).write(
        ItemsCompanion(
          placeId: Value(previous),
          placeAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }
  });

  /// Hides every item of [ids] at once; photos stay until [finishDelete].
  Future<void> deleteMany(Set<String> ids) =>
      (_db.update(_db.items)
            ..where((t) => t.id.isIn(ids) & t.deletedAt.isNull()))
          .write(_deletion(_millis()));

  /// Brings back the items of [ids] whose delete is not finished yet.
  Future<void> undoDeleteMany(Set<String> ids) =>
      (_db.update(_db.items)..where(
            (t) => t.id.isIn(ids) & t.deletedAt.isNotNull() & t.purged.not(),
          ))
          .write(_restoration(_millis()));

  /// Hides the item at once; its photo stays until [finishDelete].
  Future<void> delete(String id) =>
      (_db.update(_db.items)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .write(_deletion(_millis()));

  /// Brings back a deleted item, unless its delete was already finished.
  Future<void> undoDelete(String id) =>
      (_db.update(_db.items)..where(
            (t) => t.id.equals(id) & t.deletedAt.isNotNull() & t.purged.not(),
          ))
          .write(_restoration(_millis()));

  static ItemsCompanion _deletion(int now) => ItemsCompanion(
    deletedAt: Value(now),
    deletedChangedAt: Value(now),
    updatedAt: Value(now),
  );

  static ItemsCompanion _restoration(int now) => ItemsCompanion(
    deletedAt: const Value(null),
    deletedChangedAt: Value(now),
    updatedAt: Value(now),
  );

  /// Gives [id] the photo copy [photoFile], fetched from the cloud. Changes
  /// no synced detail, so no stamp. Returns false, changing nothing, when
  /// the item has a photo already or its delete is final.
  Future<bool> attachFetchedPhoto(String id, String photoFile) async {
    final changed =
        await (_db.update(_db.items)..where(
              (t) => t.id.equals(id) & t.photoFile.isNull() & t.purged.not(),
            ))
            .write(
              ItemsCompanion(
                photoFile: Value(photoFile),
                photoIsCopy: const Value(true),
              ),
            );
    return changed > 0;
  }

  /// Makes a delete final: removes the photo and clears the record, which
  /// stays as a deletion marker. Does nothing if the item was brought back.
  Future<void> finishDelete(String id) async {
    final photoFile = await _db.transaction(() async {
      final item =
          await (_db.select(_db.items)..where(
                (t) =>
                    t.id.equals(id) & t.deletedAt.isNotNull() & t.purged.not(),
              ))
              .getSingleOrNull();
      if (item == null) return null;
      await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          name: const Value(null),
          nameKey: const Value(''),
          placeId: const Value(null),
          photoFile: const Value(null),
          purged: const Value(true),
        ),
      );
      return item.photoFile;
    });
    // After the record: if the app stops in between, [cleanUp] removes the
    // files as orphans.
    if (photoFile != null) await _photos.remove(photoFile);
  }

  /// At start-up: finishes deletes whose undo time ended with the app, and
  /// removes photo files that belong to no item.
  /// [cache], the app's cache folder, is tidied too when given.
  Future<void> cleanUp({Directory? cache}) async {
    final unfinished = await (_db.select(
      _db.items,
    )..where((t) => t.deletedAt.isNotNull() & t.purged.not())).get();
    for (final item in unfinished) {
      await finishDelete(item.id);
    }
    final query = _db.selectOnly(_db.items)
      ..addColumns([_db.items.photoFile])
      ..where(_db.items.photoFile.isNotNull());
    final kept = await query.map((row) => row.read(_db.items.photoFile)!).get();
    await _photos.removeAllExcept(kept.toSet());
    if (cache != null) await _cleanUpCache(cache);
  }

  /// Export and import files in the app's cache (specs/007-export-import-
  /// release, data-model.md, Jobs.exportCleanup, Jobs.importStaging): no
  /// export or import runs at start-up, so partial exports, staged photos
  /// and picked copies all go; finished exports go after a day.
  Future<void> _cleanUpCache(Directory cache) async {
    final dayAgo = _now().subtract(const Duration(days: 1));
    final exports = Directory(p.join(cache.path, 'exports'));
    if (await exports.exists()) {
      await for (final entity in exports.list()) {
        final partial = p.basename(entity.path).startsWith('.partial-');
        if (partial || (await entity.stat()).modified.isBefore(dayAgo)) {
          await _deleteQuietly(entity);
        }
      }
    }
    for (final name in ['imports', 'file_picker']) {
      final dir = Directory(p.join(cache.path, name));
      if (!await dir.exists()) continue;
      await for (final entity in dir.list()) {
        await _deleteQuietly(entity);
      }
    }
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      // In use or gone: the next start-up tries again.
      debugPrint('Clean-up of $entity failed: $error');
    }
  }

  Stream<ItemView?> watchItem(String id) =>
      _query(where: (items, places) => items.id.equals(id))
          .watchSingleOrNull()
          .asyncMap(
            (row) async => row == null ? null : _toView(row, await _tree()),
          );

  Stream<List<ItemView>> watchRecent() =>
      _query(limit: recentLimit).watch().asyncMap(_toViews);

  /// The live items directly in [placeId], newest first.
  Stream<List<ItemView>> watchInPlace(String placeId) =>
      _query(where: (items, places) => items.placeId.equals(placeId))
          .watch()
          .asyncMap(_toViews);

  /// Items where every word of [query] starts a word of the name or of any
  /// place of the path, ignoring case and accents. An empty query gives the
  /// recent items.
  Stream<List<ItemView>> watchSearch(String query) {
    final queryKey = searchKey(query);
    if (queryKey.isEmpty) return watchRecent();
    // Paths cannot be matched in one SQL join; with thousands of items a
    // scan in memory stays far under the 0.5 s goal (research.md).
    return _query().watch().asyncMap((rows) async {
      final tree = await _tree();
      return [
        for (final row in rows)
          if (matchesWords(queryKey, [
            row.readTable(_db.items).nameKey,
            ...tree.pathKeys(row.readTable(_db.items).placeId),
          ]))
            _toView(row, tree),
      ];
    });
  }

  JoinedSelectStatement<HasResultSet, dynamic> _query({
    Expression<bool> Function($ItemsTable items, $PlacesTable places)? where,
    int? limit,
  }) {
    final items = _db.items;
    final places = _db.places;
    final query = _db.select(items).join([
      leftOuterJoin(places, places.id.equalsExp(items.placeId)),
    ]);
    var condition = items.deletedAt.isNull();
    if (where != null) condition = condition & where(items, places);
    query
      ..where(condition)
      ..orderBy([
        OrderingTerm.desc(items.updatedAt),
        OrderingTerm.asc(items.id),
      ]);
    if (limit != null) query.limit(limit);
    return query;
  }

  /// The live places, read in the same run as the items they complete.
  Future<PlaceTree> _tree() async => PlaceTree(
    await (_db.select(_db.places)..where((t) => t.deletedAt.isNull())).get(),
  );

  Future<List<ItemView>> _toViews(List<TypedResult> rows) async {
    final tree = await _tree();
    return [for (final row in rows) _toView(row, tree)];
  }

  ItemView _toView(TypedResult row, PlaceTree tree) {
    final item = row.readTable(_db.items);
    final place = tree[item.placeId];
    return ItemView(
      id: item.id,
      name: item.name,
      placeId: place?.id,
      placePath: tree.path(place?.id),
      photoFile: item.photoFile,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        item.updatedAt,
        isUtc: true,
      ),
    );
  }

  Future<void> _markPlaceUsed(String placeId, int now) =>
      (_db.update(_db.places)..where((t) => t.id.equals(placeId))).write(
        PlacesCompanion(lastUsedAt: Value(now), updatedAt: Value(now)),
      );
}

/// The photo identity in a photo file name: its stem.
String photoIdOf(String photoFile) {
  final dot = photoFile.lastIndexOf('.');
  return dot < 0 ? photoFile : photoFile.substring(0, dot);
}
