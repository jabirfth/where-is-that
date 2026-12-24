import 'package:flutter/foundation.dart';

import 'codec.dart';

/// The data of one sync file: see specs/004-cloud-sync/data-model.md,
/// "Sync file". Every stamp is a hybrid-clock millisecond value.
@immutable
class Snapshot {
  const Snapshot({
    required this.device,
    required this.writtenAt,
    required this.places,
    required this.items,
    this.settings = const {},
  });

  /// The format this version reads and writes.
  static const currentFormat = 1;

  final String device;
  final int writtenAt;
  final Map<String, PlaceRecord> places;
  final Map<String, ItemRecord> items;
  final Map<String, SettingRecord> settings;

  Map<String, Object?> toJson() => {
    'format': currentFormat,
    'device': device,
    'writtenAt': writtenAt,
    'places': [for (final id in _sortedKeys(places)) places[id]!.toJson()],
    'items': [for (final id in _sortedKeys(items)) items[id]!.toJson()],
    'settings': [
      for (final key in _sortedKeys(settings)) settings[key]!.toJson(),
    ],
  };

  /// Throws [NewerFormat] for a file from a newer app, and [DamagedFile]
  /// when a field is missing or has the wrong type.
  factory Snapshot.fromJson(Map<String, Object?> json) {
    final format = json['format'];
    if (format is int && format > currentFormat) throw NewerFormat(format);
    return _guard(() {
      if (format != currentFormat) throw const DamagedFile('format');
      final places = [
        for (final p in json['places']! as List) PlaceRecord._fromJson(_map(p)),
      ];
      final items = [
        for (final i in json['items']! as List) ItemRecord._fromJson(_map(i)),
      ];
      final settings = [
        for (final s in (json['settings'] as List?) ?? const [])
          SettingRecord._fromJson(_map(s)),
      ];
      return Snapshot(
        device: json['device']! as String,
        writtenAt: json['writtenAt']! as int,
        places: {for (final p in places) p.id: p},
        items: {for (final i in items) i.id: i},
        settings: {for (final s in settings) s.key: s},
      );
    });
  }

  @override
  bool operator ==(Object other) =>
      other is Snapshot &&
      other.device == device &&
      other.writtenAt == writtenAt &&
      mapEquals(other.places, places) &&
      mapEquals(other.items, items) &&
      mapEquals(other.settings, settings);

  @override
  int get hashCode =>
      Object.hash(device, writtenAt, places.length, items.length);
}

/// A sync file written by a newer version of the app.
class NewerFormat implements Exception {
  const NewerFormat(this.format);

  final int format;

  @override
  String toString() => 'NewerFormat($format)';
}

@immutable
class PlaceRecord {
  const PlaceRecord({
    required this.id,
    required this.name,
    required this.nameAt,
    required this.parent,
    required this.parentAt,
    required this.deleted,
    required this.deletedAt,
    required this.lastUsedAt,
  });

  final String id;
  final String name;
  final int nameAt;

  /// The containing place; null at the top level.
  final String? parent;
  final int parentAt;
  final bool deleted;

  /// Stamp of the last change to [deleted].
  final int deletedAt;
  final int lastUsedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'nameAt': nameAt,
    'parent': parent,
    'parentAt': parentAt,
    'deleted': deleted,
    'deletedAt': deletedAt,
    'lastUsedAt': lastUsedAt,
  };

  factory PlaceRecord._fromJson(Map<String, Object?> json) => PlaceRecord(
    id: json['id']! as String,
    name: json['name']! as String,
    nameAt: json['nameAt']! as int,
    parent: json['parent'] as String?,
    parentAt: json['parentAt']! as int,
    deleted: json['deleted']! as bool,
    deletedAt: json['deletedAt']! as int,
    lastUsedAt: json['lastUsedAt']! as int,
  );

  PlaceRecord copyWith({
    String? name,
    int? nameAt,
    String? Function()? parent,
    int? parentAt,
    bool? deleted,
    int? deletedAt,
    int? lastUsedAt,
  }) => PlaceRecord(
    id: id,
    name: name ?? this.name,
    nameAt: nameAt ?? this.nameAt,
    parent: parent == null ? this.parent : parent(),
    parentAt: parentAt ?? this.parentAt,
    deleted: deleted ?? this.deleted,
    deletedAt: deletedAt ?? this.deletedAt,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaceRecord &&
      other.id == id &&
      other.name == name &&
      other.nameAt == nameAt &&
      other.parent == parent &&
      other.parentAt == parentAt &&
      other.deleted == deleted &&
      other.deletedAt == deletedAt &&
      other.lastUsedAt == lastUsedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    nameAt,
    parent,
    parentAt,
    deleted,
    deletedAt,
    lastUsedAt,
  );

  @override
  String toString() => 'PlaceRecord(${toJson()})';
}

@immutable
class ItemRecord {
  const ItemRecord({
    required this.id,
    required int this.createdAt,
    this.photo,
    this.name,
    required int this.nameAt,
    this.place,
    required int this.placeAt,
    required this.deleted,
    required this.deletedAt,
  });

  /// A final delete: only the deletion is known; in a merge it contributes
  /// nothing else.
  const ItemRecord.purged({required this.id, required this.deletedAt})
    : createdAt = null,
      photo = null,
      name = null,
      nameAt = null,
      place = null,
      placeAt = null,
      deleted = true;

  final String id;
  final int? createdAt;

  /// The photo identity; null when the item has none.
  final String? photo;
  final String? name;
  final int? nameAt;

  /// The item's place; null for "No place".
  final String? place;
  final int? placeAt;
  final bool deleted;

  /// Stamp of the last change to [deleted].
  final int deletedAt;

  bool get isPurged => nameAt == null;

  Map<String, Object?> toJson() => isPurged
      ? {'id': id, 'deleted': true, 'deletedAt': deletedAt}
      : {
          'id': id,
          'createdAt': createdAt,
          'photo': photo,
          'name': name,
          'nameAt': nameAt,
          'place': place,
          'placeAt': placeAt,
          'deleted': deleted,
          'deletedAt': deletedAt,
        };

  factory ItemRecord._fromJson(Map<String, Object?> json) {
    final id = json['id']! as String;
    final deleted = json['deleted']! as bool;
    final deletedAt = json['deletedAt']! as int;
    if (!json.containsKey('nameAt')) {
      if (!deleted) throw const DamagedFile('live item without details');
      return ItemRecord.purged(id: id, deletedAt: deletedAt);
    }
    return ItemRecord(
      id: id,
      createdAt: json['createdAt']! as int,
      photo: json['photo'] as String?,
      name: json['name'] as String?,
      nameAt: json['nameAt']! as int,
      place: json['place'] as String?,
      placeAt: json['placeAt']! as int,
      deleted: deleted,
      deletedAt: deletedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ItemRecord &&
      other.id == id &&
      other.createdAt == createdAt &&
      other.photo == photo &&
      other.name == name &&
      other.nameAt == nameAt &&
      other.place == place &&
      other.placeAt == placeAt &&
      other.deleted == deleted &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode => Object.hash(
    id,
    createdAt,
    photo,
    name,
    nameAt,
    place,
    placeAt,
    deleted,
    deletedAt,
  );

  @override
  String toString() => 'ItemRecord(${toJson()})';
}

/// A preference shared between phones. None exists yet.
@immutable
class SettingRecord {
  const SettingRecord({
    required this.key,
    required this.value,
    required this.at,
  });

  final String key;
  final String value;
  final int at;

  Map<String, Object?> toJson() => {'key': key, 'value': value, 'at': at};

  factory SettingRecord._fromJson(Map<String, Object?> json) => SettingRecord(
    key: json['key']! as String,
    value: json['value']! as String,
    at: json['at']! as int,
  );

  @override
  bool operator ==(Object other) =>
      other is SettingRecord &&
      other.key == key &&
      other.value == value &&
      other.at == at;

  @override
  int get hashCode => Object.hash(key, value, at);
}

List<String> _sortedKeys(Map<String, Object?> map) => map.keys.toList()..sort();

Map<String, Object?> _map(Object? value) => value! as Map<String, Object?>;

/// Turns missing fields and wrong types into [DamagedFile].
T _guard<T>(T Function() read) {
  try {
    return read();
  } on DamagedFile {
    rethrow;
  } on TypeError catch (error) {
    throw DamagedFile(error);
  }
}
