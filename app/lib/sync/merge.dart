import 'dart:math' as math;

import 'snapshot.dart';

/// Merges snapshots from any number of phones into one, by the rules of
/// specs/004-cloud-sync/data-model.md, "Merge rules".
///
/// Pure: no I/O. The result does not depend on the order or grouping of
/// [snapshots], and merging a snapshot again changes nothing, so phones
/// converge whatever order they sync in.
Snapshot merge(
  Iterable<Snapshot> snapshots, {
  required String device,
  required int writtenAt,
}) {
  final places = <String, List<PlaceRecord>>{};
  final items = <String, List<ItemRecord>>{};
  final settings = <String, SettingRecord>{};
  for (final snapshot in snapshots) {
    for (final p in snapshot.places.values) {
      (places[p.id] ??= []).add(p);
    }
    for (final i in snapshot.items.values) {
      (items[i.id] ??= []).add(i);
    }
    for (final s in snapshot.settings.values) {
      final current = settings[s.key];
      settings[s.key] = current == null ? s : _laterSetting(current, s);
    }
  }
  return Snapshot(
    device: device,
    writtenAt: writtenAt,
    places: {
      for (final MapEntry(:key, :value) in places.entries)
        key: _mergePlace(value),
    },
    items: {
      for (final MapEntry(:key, :value) in items.entries)
        key: _mergeItem(value),
    },
    settings: settings,
  );
}

/// A value and the stamp of its last change. The later stamp wins; equal
/// stamps are decided by comparing the values, null lowest, so every phone
/// makes the same choice.
typedef _Register<T> = ({T value, int at});

_Register<T> _later<T>(_Register<T> a, _Register<T> b) {
  if (a.at != b.at) return a.at > b.at ? a : b;
  return _compare(a.value, b.value) >= 0 ? a : b;
}

int _compare(Object? a, Object? b) => switch ((a, b)) {
  (null, null) => 0,
  (null, _) => -1,
  (_, null) => 1,
  (final String x, final String y) => x.compareTo(y),
  (final bool x, final bool y) => (x ? 1 : 0) - (y ? 1 : 0),
  _ => throw ArgumentError('Cannot compare $a and $b'),
};

_Register<T> _latest<T>(Iterable<_Register<T>> registers) =>
    registers.reduce(_later);

/// A deletion wins only if it is later than every detail; otherwise the
/// record is live with its latest details (FR-008).
bool _staysDeleted(_Register<bool> deletion, int latestDetail) =>
    deletion.value && deletion.at > latestDetail;

PlaceRecord _mergePlace(List<PlaceRecord> copies) {
  if (copies.length == 1) return _resolvePlace(copies.single);
  final name = _latest(copies.map((c) => (value: c.name, at: c.nameAt)));
  final parent = _latest(copies.map((c) => (value: c.parent, at: c.parentAt)));
  final deletion = _latest(
    copies.map((c) => (value: c.deleted, at: c.deletedAt)),
  );
  return PlaceRecord(
    id: copies.first.id,
    name: name.value,
    nameAt: name.at,
    parent: parent.value,
    parentAt: parent.at,
    deleted: _staysDeleted(deletion, math.max(name.at, parent.at)),
    deletedAt: deletion.at,
    lastUsedAt: copies.map((c) => c.lastUsedAt).reduce(math.max),
  );
}

PlaceRecord _resolvePlace(PlaceRecord p) {
  final deleted = _staysDeleted((
    value: p.deleted,
    at: p.deletedAt,
  ), math.max(p.nameAt, p.parentAt));
  return deleted == p.deleted ? p : p.copyWith(deleted: deleted);
}

ItemRecord _mergeItem(List<ItemRecord> copies) {
  final deletion = _latest(
    copies.map((c) => (value: c.deleted, at: c.deletedAt)),
  );
  // A purged copy knows nothing but its deletion.
  final full = [
    for (final c in copies)
      if (!c.isPurged) c,
  ];
  if (full.isEmpty) {
    return ItemRecord.purged(id: copies.first.id, deletedAt: deletion.at);
  }
  final name = _latest(full.map((c) => (value: c.name, at: c.nameAt!)));
  final place = _latest(full.map((c) => (value: c.place, at: c.placeAt!)));
  final photos = [
    for (final c in full)
      if (c.photo case final photo?) photo,
  ]..sort();
  // Details stay even when deleted: an edit made later on another phone
  // must find them. Each phone drops them when it purges the item.
  final deleted = _staysDeleted(deletion, math.max(name.at, place.at));
  return ItemRecord(
    id: copies.first.id,
    createdAt: full.map((c) => c.createdAt!).reduce(math.min),
    photo: photos.firstOrNull,
    name: name.value,
    nameAt: name.at,
    place: place.value,
    placeAt: place.at,
    deleted: deleted,
    deletedAt: deletion.at,
  );
}

SettingRecord _laterSetting(SettingRecord a, SettingRecord b) {
  if (a.at != b.at) return a.at > b.at ? a : b;
  return a.value.compareTo(b.value) >= 0 ? a : b;
}
