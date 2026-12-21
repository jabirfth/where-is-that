import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'names.dart';
import 'photo_source.dart';
import 'photo_store.dart';
import 'search_key.dart';

/// An item as the screens show it, with the name of its place.
class ItemView {
  const ItemView({
    required this.id,
    required this.name,
    required this.placeId,
    required this.placeName,
    required this.photoFile,
    required this.updatedAt,
  });

  final String id;
  final String? name;
  final String? placeId;
  final String? placeName;
  final String photoFile;
  final DateTime updatedAt;
}

class ItemRepository {
  ItemRepository(this._db, this._photos, {required this._now});

  static const recentLimit = 50;

  final AppDatabase _db;
  final PhotoStore _photos;
  final DateTime Function() _now;

  int _millis() => _now().toUtc().millisecondsSinceEpoch;

  /// Copies the photo, then records the item in the last-used place.
  /// Throws [RecordFailure] and leaves nothing behind on error.
  Future<String> record(PickedPhoto photo) async {
    final photoFile = await _photos.save(photo.path);
    try {
      return await _db.transaction(() async {
        final now = _millis();
        final lastPlace =
            await (_db.select(_db.places)
                  ..orderBy([(t) => OrderingTerm.desc(t.lastUsedAt)])
                  ..limit(1))
                .getSingleOrNull();
        final id = const Uuid().v4();
        await _db
            .into(_db.items)
            .insert(
              ItemsCompanion.insert(
                id: id,
                placeId: Value(lastPlace?.id),
                photoFile: Value(photoFile),
                createdAt: now,
                updatedAt: now,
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

  /// Sets the name; blank text removes it.
  Future<void> rename(String id, String? name) async {
    final cleaned = cleanName(name);
    await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
      ItemsCompanion(
        name: Value(cleaned),
        nameKey: Value(searchKey(cleaned ?? '')),
        updatedAt: Value(_millis()),
      ),
    );
  }

  /// Puts the item in another place, which becomes the last used.
  Future<void> move(String id, String placeId) => _db.transaction(() async {
    final now = _millis();
    await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
      ItemsCompanion(placeId: Value(placeId), updatedAt: Value(now)),
    );
    await _markPlaceUsed(placeId, now);
  });

  /// Hides the item at once; its photo stays until [finishDelete].
  Future<void> delete(String id) =>
      (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(deletedAt: Value(_millis())),
      );

  /// Brings back a deleted item, unless its delete was already finished.
  Future<void> undoDelete(String id) =>
      (_db.update(_db.items)
            ..where((t) => t.id.equals(id) & t.photoFile.isNotNull()))
          .write(const ItemsCompanion(deletedAt: Value(null)));

  /// Makes a delete final: removes the photo and clears the record, which
  /// stays as a deletion marker. Does nothing if the item was brought back.
  Future<void> finishDelete(String id) async {
    final photoFile = await _db.transaction(() async {
      final item =
          await (_db.select(_db.items)..where(
                (t) =>
                    t.id.equals(id) &
                    t.deletedAt.isNotNull() &
                    t.photoFile.isNotNull(),
              ))
              .getSingleOrNull();
      if (item == null) return null;
      await (_db.update(_db.items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          name: const Value(null),
          nameKey: const Value(''),
          placeId: const Value(null),
          photoFile: const Value(null),
          updatedAt: Value(_millis()),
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
  Future<void> cleanUp() async {
    final unfinished = await (_db.select(
      _db.items,
    )..where((t) => t.deletedAt.isNotNull() & t.photoFile.isNotNull())).get();
    for (final item in unfinished) {
      await finishDelete(item.id);
    }
    final query = _db.selectOnly(_db.items)
      ..addColumns([_db.items.photoFile])
      ..where(_db.items.photoFile.isNotNull());
    final kept = await query.map((row) => row.read(_db.items.photoFile)!).get();
    await _photos.removeAllExcept(kept.toSet());
  }

  Stream<ItemView?> watchItem(String id) =>
      _query(where: (items, places) => items.id.equals(id))
          .watchSingleOrNull()
          .map(_toViewOrNull);

  Stream<List<ItemView>> watchRecent() =>
      _query(limit: recentLimit).watch().map(_toViews);

  /// Items where every word of [query] starts a word of the name or of the
  /// place, ignoring case and accents. An empty query gives the recent items.
  Stream<List<ItemView>> watchSearch(String query) {
    final words = searchKey(query).split(' ').where((w) => w.isNotEmpty);
    if (words.isEmpty) return watchRecent();
    // Search keys hold only letters, digits and single spaces, so a word
    // can never contain a LIKE wildcard.
    Expression<bool> startsAWord(GeneratedColumn<String> key, String word) =>
        key.like('$word%') | key.like('% $word%');
    return _query(
      where: (items, places) => words
          .map(
            (word) =>
                startsAWord(items.nameKey, word) |
                startsAWord(places.nameKey, word),
          )
          .reduce((a, b) => a & b),
    ).watch().map(_toViews);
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

  ItemView? _toViewOrNull(TypedResult? row) =>
      row == null ? null : _toView(row);

  List<ItemView> _toViews(List<TypedResult> rows) => rows.map(_toView).toList();

  ItemView _toView(TypedResult row) {
    final item = row.readTable(_db.items);
    final place = row.readTableOrNull(_db.places);
    return ItemView(
      id: item.id,
      name: item.name,
      placeId: place?.id,
      placeName: place?.name,
      photoFile: item.photoFile!,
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
