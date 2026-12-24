import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';
import 'item_repository.dart';
import 'photo_source.dart';
import 'photo_store.dart';
import 'place_repository.dart';
import 'stamp_clock.dart';

/// Opened in `main.dart` and given to the app through an override.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('Override databaseProvider'),
);

/// Built in `main.dart` on the app's support folder.
final photoStoreProvider = Provider<PhotoStore>(
  (ref) => throw UnimplementedError('Override photoStoreProvider'),
);

final photoSourceProvider = Provider<PhotoSource>(
  (ref) => ImagePickerPhotoSource(),
);

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// One clock for every change stamp of the app, seeded in `main.dart`.
final stampClockProvider = Provider<StampClock>(
  (ref) => StampClock(ref.watch(clockProvider)),
);

final itemRepositoryProvider = Provider<ItemRepository>(
  (ref) => ItemRepository(
    ref.watch(databaseProvider),
    ref.watch(photoStoreProvider),
    stamps: ref.watch(stampClockProvider),
  ),
);

final placeRepositoryProvider = Provider<PlaceRepository>(
  (ref) => PlaceRepository(
    ref.watch(databaseProvider),
    stamps: ref.watch(stampClockProvider),
  ),
);
