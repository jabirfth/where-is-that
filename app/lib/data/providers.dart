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

import 'package:share_plus/share_plus.dart';

import '../crypto/kdf.dart';
import '../crypto/key_vault.dart';
import '../sync/account.dart';
import '../sync/device.dart';
import '../sync/encryption.dart';
import '../sync/google_account.dart';
import '../sync/photo_codec.dart';
import '../sync/photo_sync.dart';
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

final photoCompressorProvider = Provider<PhotoCompressor>(
  (ref) => const NativePhotoCompressor(),
);

final deviceProvider = Provider<Device>((ref) => const ChannelDevice());

/// The phone's protected storage for the account's keys.
final keyVaultProvider = Provider<KeyVault>((ref) => SecureKeyVault());

/// Argon2id and HKDF; tests use fast costs.
final kdfProvider = Provider<Kdf>((ref) => const StandardKdf());

/// Sends text to another app, such as a password manager.
final shareTextProvider = Provider<Future<void> Function(String)>(
  (ref) => (text) async {
    await SharePlus.instance.share(ShareParams(text: text));
  },
);

/// The account's encryption (specs/006-cloud-encryption).
final encryptionProvider = Provider<Encryption>((ref) {
  final encryption = Encryption(
    db: ref.watch(databaseProvider),
    vault: ref.watch(keyVaultProvider),
    kdf: ref.watch(kdfProvider),
    stamps: ref.watch(stampClockProvider),
    account: ref.watch(accountProvider),
  );
  ref.onDispose(encryption.dispose);
  unawaited(encryption.start());
  return encryption;
});

/// Photo transfers (specs/005-photo-sync), run by the sync engine.
final photoSyncProvider = Provider<PhotoSync>((ref) {
  final photos = PhotoSync(
    db: ref.watch(databaseProvider),
    photos: ref.watch(photoStoreProvider),
    items: ref.watch(itemRepositoryProvider),
    account: ref.watch(accountProvider),
    shared: ref.watch(sharedSettingsProvider),
    compressor: ref.watch(photoCompressorProvider),
    device: ref.watch(deviceProvider),
    now: ref.watch(clockProvider),
    encryption: ref.watch(encryptionProvider),
  );
  ref.onDispose(photos.dispose);
  unawaited(photos.start());
  return photos;
});

/// Started when first read; reads the saved sync state.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    db: ref.watch(databaseProvider),
    stamps: ref.watch(stampClockProvider),
    account: ref.watch(accountProvider),
    now: ref.watch(clockProvider),
    photos: ref.watch(photoSyncProvider),
    encryption: ref.watch(encryptionProvider),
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
  // Switching encryption on or off, unlocking and changing a secret sync
  // at once, as the photo backup switch does.
  ref.watch(encryptionProvider).onChanged = scheduler.syncNow;
  ref.onDispose(scheduler.dispose);
  return scheduler;
});
