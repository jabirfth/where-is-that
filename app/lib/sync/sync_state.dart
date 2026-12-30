import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../data/database.dart';
import '../data/names.dart';
import '../data/search_key.dart';
import '../data/stamp_clock.dart';
import 'apart.dart';
import 'snapshot.dart';

/// Reads the local tables into a [Snapshot] and writes a merged one back.
class SyncState {
  SyncState(this._db, this._stamps);

  final AppDatabase _db;
  final StampClock _stamps;

  /// Stamp of the latest deletion or removal still in force, if any.
  Future<int?> lastDeletionAt() async {
    final row = await _db
        .customSelect(
          'SELECT max(coalesce((SELECT max(deleted_changed_at) FROM items '
          'WHERE deleted_at IS NOT NULL), 0), coalesce((SELECT '
          'max(deleted_changed_at) FROM places WHERE deleted_at IS NOT NULL), '
          '0)) AS top',
        )
        .getSingle();
    final top = row.read<int>('top');
    return top == 0 ? null : top;
  }

  /// Every place, item and deletion, as this phone knows them.
  Future<Snapshot> export(String deviceId) => _db.transaction(() async {
    final places = await _db.select(_db.places).get();
    final items = await _db.select(_db.items).get();
    final settings = await _db.select(_db.sharedSettings).get();
    return Snapshot(
      device: deviceId,
      writtenAt: _stamps.next(),
      places: {for (final p in places) p.id: _placeRecord(p)},
      items: {for (final i in items) i.id: _itemRecord(i)},
      settings: {
        for (final s in settings)
          s.key: SettingRecord(key: s.key, value: s.value, at: s.at),
      },
    );
  });

  static PlaceRecord _placeRecord(Place p) => PlaceRecord(
    id: p.id,
    name: p.name,
    nameAt: p.nameAt,
    parent: p.parentId,
    parentAt: p.parentAt,
    deleted: p.deletedAt != null,
    deletedAt: p.deletedChangedAt,
    lastUsedAt: p.lastUsedAt,
  );

  static ItemRecord _itemRecord(Item i) => i.purged
      ? ItemRecord.purged(id: i.id, deletedAt: i.deletedChangedAt)
      : ItemRecord(
          id: i.id,
          createdAt: i.createdAt,
          photo: i.photoId,
          name: i.name,
          nameAt: i.nameAt,
          place: i.placeId,
          placeAt: i.placeAt,
          deleted: i.deletedAt != null,
          deletedAt: i.deletedChangedAt,
        );

  /// The records of an export file (specs/007-export-import-release,
  /// data-model.md, "Data entry"): no shared settings, and a deleted item
  /// only as a final delete, without its name or photo.
  Future<Snapshot> exportForFile() async {
    final all = await export('export');
    return Snapshot(
      device: all.device,
      writtenAt: all.writtenAt,
      places: all.places,
      items: {
        for (final MapEntry(key: id, value: item) in all.items.entries)
          id: item.deleted && !item.isPurged
              ? ItemRecord.purged(id: id, deletedAt: item.deletedAt)
              : item,
      },
    );
  }

  /// The photo of every live item that has one, as stored on this phone:
  /// its file, or null when the file is not here (never fetched).
  Future<List<({String photoId, String? photoFile, bool isCopy})>>
  livePhotos() async {
    final rows = await (_db.select(
      _db.items,
    )..where((t) => t.deletedAt.isNull() & t.photoId.isNotNull())).get();
    return [
      for (final row in rows)
        (
          photoId: row.photoId!,
          photoFile: row.photoFile,
          isCopy: row.photoIsCopy,
        ),
    ];
  }

  /// The photo IDs whose file is on this phone, for any item.
  Future<Set<String>> photoIdsWithFile() async {
    final rows = await (_db.select(
      _db.items,
    )..where((t) => t.photoId.isNotNull() & t.photoFile.isNotNull())).get();
    return {for (final row in rows) row.photoId!};
  }

  /// Writes [merged] in one transaction: on any error nothing changes.
  ///
  /// Local photo files are kept. A remote deletion only hides the item;
  /// the photo is removed by the next clean-up at start-up. References to
  /// places that do not exist become empty, so the tables stay valid.
  Future<void> apply(Snapshot merged) async {
    final top = await _db.transaction(() => _write(merged));
    _stamps.observe(top);
  }

  /// [apply] for an import, in the same transaction as attaching the
  /// imported photos: [photoFiles] maps a photo ID to its file in the photo
  /// store. A photo goes only to a kept item without a local photo file,
  /// as the phone's own (`photoIsCopy = false`).
  Future<void> applyImport(
    Snapshot merged,
    Map<String, String> photoFiles,
  ) async {
    final top = await _db.transaction(() async {
      final top = await _write(merged);
      for (final MapEntry(key: photoId, value: photoFile)
          in photoFiles.entries) {
        await (_db.update(_db.items)..where(
              (t) =>
                  t.photoId.equals(photoId) &
                  t.photoFile.isNull() &
                  t.purged.not(),
            ))
            .write(
              ItemsCompanion(
                photoFile: Value(photoFile),
                photoIsCopy: const Value(false),
              ),
            );
      }
      return top;
    });
    _stamps.observe(top);
  }

  /// The writes of [apply], inside the caller's transaction. Returns the
  /// largest stamp seen.
  Future<int> _write(Snapshot merged) async {
    var top = 0;
    {
      final places = await _db.select(_db.places).get();
      final items = await _db.select(_db.items).get();
      // Working out the rows to write takes a while with thousands of
      // items: it runs off the screen's isolate.
      final changes = await _changesApart(merged, places, items);
      top = changes.top;

      // Parents may come after their children: check references at the
      // end of the transaction only.
      await _db.customStatement('PRAGMA defer_foreign_keys = ON');
      // Small batches, so that the screen keeps drawing between them.
      for (var i = 0; i < changes.places.length; i += _batchSize) {
        await _db.batch((batch) {
          batch.insertAll(
            _db.places,
            changes.places.skip(i).take(_batchSize),
            mode: InsertMode.insertOrReplace,
          );
        });
      }
      final stored = {
        for (final s in await _db.select(_db.sharedSettings).get()) s.key: s,
      };
      for (final record in merged.settings.values) {
        final row = SharedSetting(
          key: record.key,
          value: record.value,
          at: record.at,
        );
        if (row != stored[record.key]) {
          await _db.into(_db.sharedSettings).insertOnConflictUpdate(row);
        }
        top = math.max(top, record.at);
      }
      for (var i = 0; i < changes.items.length; i += _batchSize) {
        await _db.batch((batch) {
          batch.insertAll(
            _db.items,
            changes.items.skip(i).take(_batchSize),
            mode: InsertMode.insertOrReplace,
          );
        });
      }
    }
    return top;
  }

  static const _batchSize = 250;

  // A plain function, so that the closure sent to the other isolate holds
  // nothing but its arguments.
  static Future<({List<Place> places, List<Item> items, int top})>
  _changesApart(Snapshot merged, List<Place> places, List<Item> items) =>
      runApart(() => _changes(merged, places, items));

  /// The rows of [merged] that differ from the stored ones, and the
  /// largest stamp seen.
  static ({List<Place> places, List<Item> items, int top}) _changes(
    Snapshot merged,
    List<Place> storedPlaces,
    List<Item> storedItems,
  ) {
    final places = {for (final p in storedPlaces) p.id: p};
    final items = {for (final i in storedItems) i.id: i};
    final placeIds = {...places.keys, ...merged.places.keys};
    String? known(String? id) => placeIds.contains(id) ? id : null;
    var top = 0;
    final placeRows = <Place>[];
    final itemRows = <Item>[];
    for (final record in merged.places.values) {
      final existing = places[record.id];
      final row = _placeRow(record, existing, known(record.parent));
      if (row != existing) placeRows.add(row);
      top = math.max(top, row.updatedAt);
    }
    for (final record in merged.items.values) {
      final existing = items[record.id];
      final row = _itemRow(record, existing, known(record.place));
      if (row != existing) itemRows.add(row);
      top = math.max(top, row.updatedAt);
    }
    return (places: placeRows, items: itemRows, top: top);
  }

  static Place _placeRow(PlaceRecord r, Place? existing, String? parent) {
    final name = cleanName(r.name) ?? '?';
    return Place(
      id: r.id,
      name: name,
      nameKey: searchKey(name),
      parentId: parent,
      lastUsedAt: r.lastUsedAt,
      updatedAt: [
        r.nameAt,
        r.parentAt,
        r.deletedAt,
        r.lastUsedAt,
      ].reduce(math.max),
      deletedAt: r.deleted ? (existing?.deletedAt ?? r.deletedAt) : null,
      nameAt: r.nameAt,
      parentAt: r.parentAt,
      deletedChangedAt: r.deletedAt,
    );
  }

  static Item _itemRow(ItemRecord r, Item? existing, String? place) {
    if (r.isPurged || (r.deleted && (existing?.purged ?? false))) {
      // Known here only as a deletion: keep what is stored, or a marker.
      if (existing != null) {
        return existing.copyWith(
          deletedAt: Value(existing.deletedAt ?? r.deletedAt),
          deletedChangedAt: r.deletedAt,
          updatedAt: math.max(existing.updatedAt, r.deletedAt),
        );
      }
      return Item(
        id: r.id,
        nameKey: '',
        createdAt: r.deletedAt,
        updatedAt: r.deletedAt,
        deletedAt: r.deletedAt,
        nameAt: 0,
        placeAt: 0,
        deletedChangedAt: r.deletedAt,
        purged: true,
        photoIsCopy: false,
      );
    }
    final name = cleanName(r.name);
    return Item(
      id: r.id,
      name: name,
      nameKey: searchKey(name ?? ''),
      placeId: place,
      photoFile: existing?.photoFile,
      photoId: r.photo,
      createdAt: r.createdAt!,
      updatedAt: [r.nameAt!, r.placeAt!, r.deletedAt].reduce(math.max),
      deletedAt: r.deleted ? (existing?.deletedAt ?? r.deletedAt) : null,
      nameAt: r.nameAt!,
      placeAt: r.placeAt!,
      deletedChangedAt: r.deletedAt,
      purged: false,
      photoIsCopy: existing?.photoIsCopy ?? false,
    );
  }
}
