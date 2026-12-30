import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';
import 'item_repository.dart';
import 'photo_source.dart';
import 'photo_store.dart';
import 'place_repository.dart';
import 'shared_settings.dart';
import 'stamp_clock.dart';

import 'package:share_plus/share_plus.dart';

import '../backup/exporter.dart';
import '../backup/importer.dart';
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
import '../sync/sync_state.dart';
import '../features/backup/export_job.dart';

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

/// The app's cache folder, read in `main.dart`: exports and import staging
/// live there (specs/007-export-import-release).
final cacheDirectoryProvider = Provider<Directory>(
  (ref) => throw UnimplementedError('Override cacheDirectoryProvider'),
);

/// Makes export files; reads only local data (FR-002).
final exporterProvider = Provider<Exporter>(
  (ref) => Exporter(
    SyncState(ref.watch(databaseProvider), ref.watch(stampClockProvider)),
    ref.watch(photoStoreProvider),
    ref.watch(photoCompressorProvider),
    ref.watch(deviceProvider),
    ref.watch(cacheDirectoryProvider),
    kdf: ref.watch(kdfProvider),
  ),
);

/// The running or last export, kept while the owner leaves its screen.
final exportJobProvider = Provider<ExportJob>((ref) {
  final job = ExportJob(ref.watch(exporterProvider));
  ref.onDispose(job.dispose);
  return job;
});

/// Sends a finished file to another app (research.md, "Saving and picking
/// files").
final shareFileProvider = Provider<Future<void> Function(File file)>(
  (ref) => (file) async {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: exportMimeType)]),
    );
  },
);

/// Saves a file through the system "save as" screen, chunk by chunk.
/// True once saved; false when the owner cancelled.
final saveFileProvider =
    Provider<Future<bool> Function(String name, Stream<Uint8List> data)>(
      (ref) =>
          (name, data) async =>
              await FilePicker.saveFileFromStream(
                fileName: name,
                data: data,
                mimeType: exportMimeType,
              ) !=
              null,
    );

/// Opens the system file picker. The picked file is a copy in the app's
/// cache, deleted after the import; null when the owner cancelled.
final pickFileProvider = Provider<Future<File?> Function()>(
  (ref) => () async {
    final picked = await FilePicker.pickFile(type: FileType.any);
    final path = picked?.path;
    return path == null ? null : File(path);
  },
);

/// Export files are not a registered type: any app may take them.
const exportMimeType = 'application/octet-stream';

/// Reads and applies export files, while no sync runs.
final importerProvider = Provider<Importer>(
  (ref) => Importer(
    SyncState(ref.watch(databaseProvider), ref.watch(stampClockProvider)),
    ref.watch(photoStoreProvider),
    ref.watch(syncEngineProvider),
    ref.watch(deviceProvider),
    ref.watch(cacheDirectoryProvider),
    kdf: ref.watch(kdfProvider),
  ),
);
