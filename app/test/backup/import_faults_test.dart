import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/backup/importer.dart';
import 'package:whereisthat/data/photo_store.dart';

import '../support/crypto.dart';
import 'backup_harness.dart';
import 'export_fixtures.dart';

/// SC-003, FR-011: no bad file or interruption changes local data.
void main() {
  late BackupPhone a;
  late BackupPhone b;
  late File whole;

  setUp(() async {
    a = BackupPhone();
    await a.seedFast(20, placeCount: 10, withPhotos: 5);
    whole = await a.exporter.run(await a.exporter.plan(PhotoChoice.original));
    // B has data of its own, with photos.
    b = BackupPhone(start: DateTime.utc(2027, 1, 5));
    await b.seedFast(6, placeCount: 10, withPhotos: 3, prefix: 'b');
    await b.record(name: 'Recorded on B');
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  /// The picked copy, in B's cache as the file picker leaves it.
  File picked(List<int> bytes) =>
      File(p.join(b.cache.path, 'file_picker', 'export.wit'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);

  /// Runs [fault] and checks that B is exactly as before, and that the
  /// picked copy and the staged photos are gone.
  Future<void> unchanged(
    Future<void> Function() fault, {
    required Matcher throws,
  }) async {
    final records = await b.records();
    final photos = await b.photoBytesByItem();
    final files = b.photoFiles();
    await expectLater(fault(), throws);
    final after = await b.records();
    expect(after.items, records.items);
    expect(after.places, records.places);
    expect(await b.photoBytesByItem(), photos);
    expect(b.photoFiles(), files);
    expect(b.cacheFiles('file_picker'), isEmpty);
    expect(b.cacheFiles('imports'), isEmpty);
  }

  Future<void> importBytes(List<int> bytes, {Importer? importer}) async {
    final i = importer ?? b.importer;
    await i.apply(await i.read(picked(bytes)));
  }

  group('every Validation case, through read and apply', () {
    late Uint8List bytes;
    late List<int> offsets;

    setUp(() {
      bytes = whole.readAsBytesSync();
      offsets = entryOffsets(bytes);
    });

    test('not an export', () async {
      await unchanged(
        () => importBytes([0xFF, 0xD8, 0xFF, 0xD9]),
        throws: throwsA(isA<NotAnExport>()),
      );
    });

    test('a newer version', () async {
      await unchanged(
        () => importBytes(Uint8List.fromList(bytes)..[4] = 2),
        throws: throwsA(isA<NewerExport>()),
      );
    });

    test('cut at each entry and inside the photos', () async {
      for (final cut in [
        offsets[4],
        offsets[5],
        offsets[6] + 30,
        offsets[offsets.length - 2],
        bytes.length - 1,
      ]) {
        await unchanged(
          () => importBytes(bytes.sublist(0, cut)),
          throws: throwsA(isA<DamagedExport>()),
        );
      }
    });

    test('a byte changed in a photo, found only by apply', () async {
      final copy = Uint8List.fromList(bytes)..[offsets[8] - 10] ^= 0x01;
      final plan = await b.importer.read(picked(copy));
      expect(plan.photos, 5, reason: 'the summary reads fine');
      await unchanged(
        () => b.importer.apply(plan),
        throws: throwsA(isA<DamagedExport>()),
      );
    });

    test('bytes after the end, found only by apply', () async {
      final plan = await b.importer.read(picked([...bytes, 1, 2, 3]));
      await unchanged(
        () => b.importer.apply(plan),
        throws: throwsA(isA<DamagedExport>()),
      );
    });
  });

  test('a photo store failure on the third photo', () async {
    final failing = _FailingStore(b.photos, failOn: 3);
    final importer = Importer(
      b.state,
      failing,
      b.engine,
      b.device,
      b.cache,
      kdf: const FastKdf(),
    );
    await unchanged(
      () => importBytes(whole.readAsBytesSync(), importer: importer),
      throws: throwsA(isA<RecordFailure>()),
    );
    expect(failing.saved, 2);
  });

  test('not enough space, before anything is staged', () async {
    b.device.free = 2 * whole.lengthSync() + spaceMargin - 1;
    await unchanged(
      () => importBytes(whole.readAsBytesSync()),
      throws: throwsA(isA<NotEnoughSpace>()),
    );
  });

  test('a database error inside the transaction', () async {
    await b.db.customStatement(
      'CREATE TRIGGER fail_attach BEFORE UPDATE OF photo_file ON items '
      "BEGIN SELECT RAISE(ABORT, 'disk I/O error'); END",
    );
    await unchanged(
      () => importBytes(whole.readAsBytesSync()),
      throws: throwsA(anything),
    );
    await b.db.customStatement('DROP TRIGGER fail_attach');
    // The owner can try again.
    await importBytes(whole.readAsBytesSync());
    expect(await b.items.watchItem('a-i0').first, isNotNull);
  });

  test('the app killed after the photos, before the transaction', () async {
    final records = await b.records();
    final photos = await b.photoBytesByItem();
    final files = b.photoFiles();
    // What the importer has done by then: the whole file checked, every
    // photo stored. Then the app stops: no transaction, no clean-up.
    final reader = await ExportReader.open(whole);
    await reader.readData();
    final staging = Directory(p.join(b.cache.path, 'imports'))
      ..createSync(recursive: true);
    await for (final (id, bytes) in reader.photos()) {
      final staged = File(p.join(staging.path, '$id.tmp'))
        ..writeAsBytesSync(bytes);
      await b.photos.saveImported(id, staged, '.jpg');
    }
    await reader.close();
    picked(whole.readAsBytesSync());
    expect(b.photoFiles(), isNot(files));

    // The next start-up.
    await b.items.cleanUp(cache: b.cache);
    final after = await b.records();
    expect(after.items, records.items);
    expect(after.places, records.places);
    expect(await b.photoBytesByItem(), photos);
    expect(b.photoFiles(), files);
    expect(b.cacheFiles('file_picker'), isEmpty);
    expect(b.cacheFiles('imports'), isEmpty);
  });
}

/// Fails the [failOn]th import into the store, as a full disk would.
class _FailingStore implements PhotoStore {
  _FailingStore(this._store, {required this.failOn});

  final PhotoStore _store;
  final int failOn;
  int saved = 0;

  @override
  Future<String> saveImported(String photoId, File staged, String ext) async {
    if (saved + 1 == failOn) {
      await staged.delete();
      throw const RecordFailure('No space left on device');
    }
    final name = await _store.saveImported(photoId, staged, ext);
    saved++;
    return name;
  }

  @override
  Future<String> save(String sourcePath) => _store.save(sourcePath);

  @override
  Future<String> saveCopy(String photoId, List<int> bytes) =>
      _store.saveCopy(photoId, bytes);

  @override
  File photo(String photoFile) => _store.photo(photoFile);

  @override
  File thumbnail(String photoFile) => _store.thumbnail(photoFile);

  @override
  Future<void> remove(String photoFile) => _store.remove(photoFile);

  @override
  Future<void> removeAllExcept(Set<String> keep) =>
      _store.removeAllExcept(keep);
}
