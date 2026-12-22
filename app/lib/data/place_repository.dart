import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'names.dart';
import 'search_key.dart';

class PlaceRepository {
  PlaceRepository(this._db, {required this._now});

  final AppDatabase _db;
  final DateTime Function() _now;

  /// All places, the latest used first.
  Stream<List<Place>> watchPlaces() =>
      (_db.select(_db.places)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([
              (t) => OrderingTerm.desc(t.lastUsedAt),
              (t) => OrderingTerm.asc(t.nameKey),
            ]))
          .watch();

  /// Returns the place whose search key matches [name], or creates it.
  /// Throws [ArgumentError] when [name] has no letter or digit.
  Future<Place> findOrCreate(String name) async {
    final cleaned = cleanName(name);
    final key = searchKey(cleaned ?? '');
    if (cleaned == null || key.isEmpty) {
      throw ArgumentError.value(name, 'name', 'has no letter or digit');
    }
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.places)..where(
                (t) =>
                    t.nameKey.equals(key) &
                    t.parentId.isNull() &
                    t.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (existing != null) return existing;
      final now = _now().toUtc().millisecondsSinceEpoch;
      final place = Place(
        id: const Uuid().v4(),
        name: cleaned,
        nameKey: key,
        lastUsedAt: now,
        updatedAt: now,
      );
      await _db.into(_db.places).insert(place);
      return place;
    });
  }
}
