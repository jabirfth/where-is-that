import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/photo_store.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/encryption.dart';
import 'package:whereisthat/sync/photo_sync.dart';
import 'package:whereisthat/sync/sync_engine.dart';

import '../support/crypto.dart';
import '../support/fake_account.dart';
import '../support/fake_store.dart';
import '../support/fakes.dart';
import '../support/test_database.dart';

/// One phone with real photo files in a temporary folder, a fake cloud,
/// a fake network and a fake compressor.
class PhotoPhone {
  PhotoPhone({FakeStore? cloud, DateTime? start})
    : db = testDatabase(),
      root = Directory.systemTemp.createTempSync('photo_sync_'),
      camera = Directory.systemTemp.createTempSync('camera_') {
    final clock = TickingClock(start);
    now = clock.call;
    stamps = StampClock(now);
    account = FakeAccount(store: cloud);
    photos = FilePhotoStore(root, CopyThumbnailer());
    items = ItemRepository(db, photos, stamps: stamps, now: now);
    places = PlaceRepository(db, stamps: stamps);
    settings = LocalSettingsStore(db);
    shared = SharedSettingsStore(db, stamps);
    encryption = Encryption(
      db: db,
      vault: vault,
      kdf: const FastKdf(),
      stamps: stamps,
      account: account,
    );
    sync = PhotoSync(
      db: db,
      encryption: encryption,
      photos: photos,
      items: items,
      account: account,
      shared: shared,
      compressor: compressor,
      device: device,
      now: () => this.cloud.now,
    );
    engine = SyncEngine(
      db: db,
      stamps: stamps,
      account: account,
      photos: sync,
      encryption: encryption,
    );
  }

  /// Syncs the state files, then waits for the photo pass it started.
  Future<void> syncAll() async {
    await engine.syncOnce();
    await sync.idle;
  }

  final AppDatabase db;
  final Directory root;
  final Directory camera;
  late final DateTime Function() now;
  late final StampClock stamps;
  late final FakeAccount account;
  late final FilePhotoStore photos;
  late final ItemRepository items;
  late final PlaceRepository places;
  late final LocalSettingsStore settings;
  late final SharedSettingsStore shared;
  final compressor = FakeCompressor();
  final device = FakeDevice();
  late final PhotoSync sync;
  late final SyncEngine engine;
  late final Encryption encryption;
  final vault = FakeKeyVault();

  FakeStore get cloud => account.cloud;

  var _shot = 0;

  /// Records an item from a new camera file with distinct bytes.
  Future<String> record() async {
    final file = File(p.join(camera.path, 'IMG_${_shot++}.jpg'))
      ..writeAsBytesSync(List<int>.generate(4096, (i) => (i * _shot) % 251));
    return items.record(PickedPhoto(file.path));
  }

  Future<Item> row(String id) =>
      (db.select(db.items)..where((t) => t.id.equals(id))).getSingle();

  /// Connected to the cloud, with photo backup on unless [photoBackup] is
  /// false.
  Future<void> connect({bool photoBackup = true}) async {
    account.signedIn = true;
    await settings.setAccount(account.email);
    if (photoBackup) await shared.setPhotoBackup(true);
  }

  /// Bytes of every photo file this phone holds, by file name.
  Map<String, List<int>> photoFiles() => {
    for (final f
        in Directory(p.join(root.path, 'photos')).existsSync()
            ? Directory(p.join(root.path, 'photos')).listSync()
            : const <FileSystemEntity>[])
      if (f is File) p.basename(f.path): f.readAsBytesSync(),
  };

  Future<void> close() async {
    engine.dispose();
    sync.dispose();
    encryption.dispose();
    await db.close();
    root.deleteSync(recursive: true);
    camera.deleteSync(recursive: true);
  }
}

/// Waits until [phone] has started a photo upload.
Future<void> uploading(PhotoPhone phone) async {
  for (var i = 0; i < 500; i++) {
    if (phone.cloud.calls.any((c) => c.startsWith('writePhoto:'))) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  throw StateError('no photo upload started');
}
