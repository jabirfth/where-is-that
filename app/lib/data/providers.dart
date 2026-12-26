import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';
import 'item_repository.dart';
import 'photo_source.dart';
import 'photo_store.dart';
import 'place_repository.dart';
import 'shared_settings.dart';
import 'stamp_clock.dart';
import '../sync/account.dart';
import '../sync/google_account.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_scheduler.dart';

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

final sharedSettingsProvider = Provider<SharedSettingsStore>(
  (ref) => SharedSettingsStore(
    ref.watch(databaseProvider),
    ref.watch(stampClockProvider),
  ),
);

/// Google Drive on Android; not available elsewhere yet (increment 7).
final accountProvider = Provider<Account>(
  (ref) => Platform.isAndroid ? GoogleAccount() : const UnsupportedAccount(),
);

/// Started when first read; reads the saved sync state.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    db: ref.watch(databaseProvider),
    stamps: ref.watch(stampClockProvider),
    account: ref.watch(accountProvider),
    now: ref.watch(clockProvider),
  );
  ref.onDispose(engine.dispose);
  unawaited(engine.start());
  return engine;
});

/// Runs sync by itself; attached to the database and the app lifecycle in
/// `main.dart` only, so that widget tests keep no timers behind.
final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final engine = ref.watch(syncEngineProvider);
  final scheduler = SyncScheduler(
    sync: engine.syncOnce,
    connected: () async {
      await engine.started;
      return engine.current.connected;
    },
    lastDeletionAt: engine.lastDeletionAt,
    now: ref.watch(clockProvider),
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});
