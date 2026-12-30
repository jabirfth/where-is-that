import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/backup/importer.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/photo_store.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/sync_engine.dart';
import 'package:whereisthat/sync/snapshot.dart';
import 'package:whereisthat/sync/sync_state.dart';

import '../support/crypto.dart';
import '../support/fake_account.dart';
import '../support/fake_store.dart';
import '../support/fakes.dart';
import '../support/jpeg.dart';
import '../support/test_database.dart';

/// One simulated phone with real photo files on a temporary folder: its
/// database, photo store, cache folder and exporter. Call [close].
class BackupPhone {
  BackupPhone({DateTime? start, AppDatabase? db, FakeStore? cloud})
    : db = db ?? testDatabase(),
      root = Directory.systemTemp.createTempSync('backup_root_'),
      camera = Directory.systemTemp.createTempSync('backup_camera_'),
      cache = Directory.systemTemp.createTempSync('backup_cache_') {
    final clock = TickingClock(start);
    now = clock.call;
    stamps = StampClock(now);
    thumbnailer = CopyThumbnailer();
    photos = FilePhotoStore(root, thumbnailer);
    items = ItemRepository(this.db, photos, stamps: stamps, now: now);
    places = PlaceRepository(this.db, stamps: stamps);
    state = SyncState(this.db, stamps);
    account = FakeAccount(store: cloud);
    engine = SyncEngine(db: this.db, stamps: stamps, account: account);
    importer = Importer(
      state,
      photos,
      engine,
      device,
      cache,
      kdf: const FastKdf(),
    );
    exporter = Exporter(
      state,
      photos,
      compressor,
      device,
      cache,
      kdf: const FastKdf(),
      now: () => DateTime(2026, 12, 30, 15),
    );
  }

  final AppDatabase db;
  final Directory root;
  final Directory camera;
  final Directory cache;
  late final DateTime Function() now;
  late final StampClock stamps;
  late final CopyThumbnailer thumbnailer;
  late final FilePhotoStore photos;
  late final ItemRepository items;
  late final PlaceRepository places;
  late final SyncState state;
  final compressor = FakeCompressor();
  final device = FakeDevice();
  late final Exporter exporter;
  late final FakeAccount account;
  late final SyncEngine engine;
  late final Importer importer;
  var _shots = 0;

  /// Records an item with a camera-like photo of [bytes] bytes, named
  /// [name] and put in [placeId].
  Future<String> record({
    String? name,
    String? placeId,
    int bytes = 2000,
    String ext = '.jpg',
  }) async {
    final shot = _shots++;
    final source = File(p.join(camera.path, 'IMG_$shot$ext'))
      ..writeAsBytesSync(fakeJpeg(4000, 3000, seed: shot, bodyBytes: bytes));
    final id = await items.record(PickedPhoto(source.path));
    if (name != null) await items.rename(id, name);
    if (placeId != null) await items.move(id, placeId);
    return id;
  }

  /// [count] items in a tree of places three levels deep, with photos on
  /// the first [withPhotos].
  Future<void> seed(int count, {int withPhotos = 0, int places = 9}) async {
    final ids = <String>[];
    for (var i = 0; i < places; i++) {
      final parent = i < 3 ? null : ids[(i - 3) ~/ 2];
      ids.add(
        (await this.places.findOrCreate('Place $i', parentId: parent)).id,
      );
    }
    for (var i = 0; i < count; i++) {
      if (i < withPhotos) {
        await record(name: 'Thing $i', placeId: ids[i % ids.length]);
      } else {
        await _recordWithoutPhoto('Thing $i', ids[i % ids.length]);
      }
    }
  }

  /// Items without photos are recorded with one, which is then dropped.
  Future<void> _recordWithoutPhoto(String name, String placeId) async {
    final id = await record(name: name, placeId: placeId, bytes: 1);
    final row = await (db.select(
      db.items,
    )..where((t) => t.id.equals(id))).getSingle();
    await photos.remove(row.photoFile!);
    await (db.update(db.items)..where((t) => t.id.equals(id))).write(
      const ItemsCompanion(photoFile: Value(null), photoId: Value(null)),
    );
  }

  /// [count] items under [placeCount] places three levels deep (a tenth at
  /// the top, three tenths below, the rest at the third level), the first
  /// [withPhotos] with an own photo file. Written in one go: much faster
  /// than recording each item. Returns the item IDs.
  Future<List<String>> seedFast(
    int count, {
    int placeCount = 100,
    int withPhotos = 0,
    String prefix = 'a',
  }) async {
    final top = placeCount ~/ 10;
    final second = placeCount * 3 ~/ 10;
    String? parentOf(int i) => i < top
        ? null
        : i < top + second
        ? '$prefix-p${(i - top) % top}'
        : '$prefix-p${top + (i - top - second) % second}';
    var stamp = stamps.next();
    int next() => stamp += 1;
    final places = {
      for (var i = 0; i < placeCount; i++)
        '$prefix-p$i': PlaceRecord(
          id: '$prefix-p$i',
          name: 'Place $prefix $i',
          nameAt: next(),
          parent: parentOf(i),
          parentAt: next(),
          deleted: false,
          deletedAt: next(),
          lastUsedAt: next(),
        ),
    };
    final ids = [for (var i = 0; i < count; i++) '$prefix-i$i'];
    final items = {
      for (var i = 0; i < count; i++)
        ids[i]: ItemRecord(
          id: ids[i],
          createdAt: next(),
          photo: i < withPhotos ? '$prefix-photo$i' : null,
          name: 'Item $prefix $i',
          nameAt: next(),
          place: placeCount == 0 ? null : '$prefix-p${i % placeCount}',
          placeAt: next(),
          deleted: false,
          deletedAt: next(),
        ),
    };
    await state.apply(
      Snapshot(device: 'seed', writtenAt: 0, places: places, items: items),
    );
    for (var i = 0; i < withPhotos; i++) {
      final name = await photos.saveCopy(
        '$prefix-photo$i',
        fakeJpeg(4000, 3000, seed: i, bodyBytes: 1500 + i),
      );
      await (db.update(db.items)..where((t) => t.id.equals(ids[i]))).write(
        ItemsCompanion(photoFile: Value(name), photoIsCopy: const Value(false)),
      );
    }
    return ids;
  }

  /// Everything the owner can see: records without device and writtenAt.
  Future<({Map<String, PlaceRecord> places, Map<String, ItemRecord> items})>
  records() async {
    final s = await state.exportForFile();
    return (places: s.places, items: s.items);
  }

  /// The photo files of every item, by item ID.
  Future<Map<String, List<int>>> photoBytesByItem() async {
    final rows = await (db.select(
      db.items,
    )..where((t) => t.photoFile.isNotNull())).get();
    return {
      for (final row in rows)
        row.id: await photos.photo(row.photoFile!).readAsBytes(),
    };
  }

  /// Every file under the photo store, relative and sorted.
  List<String> photoFiles() => _filesUnder(root);

  List<String> cacheFiles(String folder) =>
      _filesUnder(Directory(p.join(cache.path, folder)));

  List<String> _filesUnder(Directory dir) => !dir.existsSync()
      ? const []
      : (dir
            .listSync(recursive: true)
            .whereType<File>()
            .map(
              (f) => p.relative(f.path, from: dir.path).replaceAll(r'\', '/'),
            )
            .toList()
          ..sort());

  Future<Uint8List> photoBytes(String itemId) async {
    final row = await (db.select(
      db.items,
    )..where((t) => t.id.equals(itemId))).getSingle();
    return photos.photo(row.photoFile!).readAsBytes();
  }

  Future<void> close() async {
    // Lets the sync an import requests end first.
    await engine.syncOnce();
    engine.dispose();
    await db.close();
    for (final dir in [root, camera, cache]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  }
}
