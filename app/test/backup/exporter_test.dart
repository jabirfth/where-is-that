import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/sync/snapshot.dart';

import '../support/jpeg.dart';
import 'backup_harness.dart';
import 'export_fixtures.dart';

void main() {
  late BackupPhone phone;

  setUp(() => phone = BackupPhone());
  tearDown(() => phone.close());

  Future<Item> row(String id) => (phone.db.select(
    phone.db.items,
  )..where((t) => t.id.equals(id))).getSingle();

  group('plan', () {
    test('counts live items, live places and photos', () async {
      await phone.seed(6, withPhotos: 4, places: 3);
      final deleted = await phone.record(name: 'Gone');
      await phone.items.delete(deleted);
      final old = await phone.places.findOrCreate('Old');
      await phone.places.remove(old.id);

      for (final choice in PhotoChoice.values) {
        final plan = await phone.exporter.plan(choice);
        expect(plan.choice, choice);
        expect(plan.items, 6);
        expect(plan.places, 3);
        expect(plan.photoCount, 4);
        expect(plan.missingPhotos, 0);
        expect(plan.isEmpty, isFalse);
      }
    });

    test('the size follows the photo choice', () async {
      for (var i = 0; i < 3; i++) {
        await phone.record(bytes: 2 << 20); // 2 MB originals.
      }
      final compressed = await phone.exporter.plan(PhotoChoice.compressed);
      final original = await phone.exporter.plan(PhotoChoice.original);
      // As kept: the sum of the files. Compressed: 300 KB each.
      expect(original.estimatedBytes, greaterThan(3 * (2 << 20)));
      expect(original.estimatedBytes, lessThan(3 * (2 << 20) + 20000));
      expect(compressed.estimatedBytes, greaterThan(3 * 300 * 1024));
      expect(compressed.estimatedBytes, lessThan(3 * 300 * 1024 + 20000));
    });

    test('a cloud copy counts at its own size when compressed', () async {
      final id = await phone.record();
      await _turnIntoCopy(phone, id, fakeJpeg(1600, 1200, bodyBytes: 5000));
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      expect(plan.estimatedBytes, lessThan(20000));
    });

    test('nothing to export without items', () async {
      await phone.places.findOrCreate('Garage');
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      expect(plan.isEmpty, isTrue);
      expect(plan.items, 0);
    });

    test('plan reads only', () async {
      await phone.seed(3, withPhotos: 2);
      final before = await phone.state.export('d');
      final files = phone.photoFiles();
      await phone.exporter.plan(PhotoChoice.compressed);
      final after = await phone.state.export('d');
      expect(after.items, before.items);
      expect(after.places, before.places);
      expect(phone.photoFiles(), files);
      expect(phone.cacheFiles('exports'), isEmpty);
    });
  });

  group('run', () {
    test('writes a file that reads back with the same records', () async {
      await phone.seed(5, withPhotos: 3);
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      final file = await phone.exporter.run(plan);

      final (reader, data, photos) = await readExport(file);
      expect(reader.header.photos, PhotoChoice.compressed);
      expect(reader.header.isProtected, isFalse);
      final local = await phone.state.exportForFile();
      expect(data.records.items, local.items);
      expect(data.records.places, local.places);
      expect(data.records.settings, isEmpty);
      expect(photos, hasLength(3));
      expect(data.missingPhotos, 0);
    });

    test('compressed passes own photos through the compressor', () async {
      final own = await phone.record();
      final copy = await phone.record();
      final copyBytes = fakeJpeg(1600, 1200, seed: 9, bodyBytes: 500);
      await _turnIntoCopy(phone, copy, copyBytes);

      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      final (_, data, photos) = await readExport(
        await phone.exporter.run(plan),
      );

      // PhotoEntry.compressed: only the own photo was compressed.
      expect(phone.compressor.compressed, hasLength(1));
      expect(
        phone.compressor.compressed.single,
        contains((await row(own)).photoId),
      );
      final byId = {for (final (id, bytes) in photos) id: bytes};
      expect(byId[(await row(copy)).photoId], copyBytes);
      expect(
        byId[(await row(own)).photoId],
        isNot(await phone.photoBytes(own)),
      );
      expect(data.photos.every((p) => p.ext == '.jpg'), isTrue);
    });

    test('original copies the bytes as kept', () async {
      final id = await phone.record(ext: '.heic');
      final plan = await phone.exporter.plan(PhotoChoice.original);
      final (reader, data, photos) = await readExport(
        await phone.exporter.run(plan),
      );
      expect(reader.header.photos, PhotoChoice.original);
      expect(phone.compressor.compressed, isEmpty);
      expect(
        photos.single.$2,
        await phone.photoBytes(id),
      ); // PhotoEntry.original
      expect(data.photos.single.ext, '.heic');
    });

    test('a missing photo file is counted and the export ends', () async {
      final kept = await phone.record();
      final lost = await phone.record();
      final lostFile = (await row(lost)).photoFile!;
      // An item from another phone whose photo never came.
      await _recordWithoutFile(phone);
      final plan = await phone.exporter.plan(PhotoChoice.original);
      expect(plan.missingPhotos, 1);
      // And one more goes between the plan and the run.
      File(p.join(phone.root.path, 'photos', lostFile)).deleteSync();

      final (_, data, photos) = await readExport(
        await phone.exporter.run(plan),
      );
      expect(data.missingPhotos, 2); // DataEntry.missingPhotos
      expect(photos.single.$1, (await row(kept)).photoId);
    });

    test('progress reports done/total up to the end', () async {
      await phone.seed(3, withPhotos: 3);
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      final reports = <(int, int)>[];
      await phone.exporter.run(plan, progress: (d, t) => reports.add((d, t)));
      expect(reports.first.$1, 1);
      expect(reports.last.$1, reports.last.$2);
      final dones = reports.map((r) => r.$1).toList();
      expect(dones, orderedEquals([...dones]..sort()));
      expect(reports.map((r) => r.$2).toSet(), hasLength(1));
    });

    test('the file is named after the day, with -2 when it exists', () async {
      await phone.seed(2, withPhotos: 1);
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      final first = await phone.exporter.run(plan);
      final second = await phone.exporter.run(plan);
      expect(p.basename(first.path), 'where-is-that-2026-12-30.wit');
      expect(p.basename(second.path), 'where-is-that-2026-12-30-2.wit');
      expect(p.dirname(first.path), p.join(phone.cache.path, 'exports'));
      expect(phone.cacheFiles('exports'), [
        'where-is-that-2026-12-30-2.wit',
        'where-is-that-2026-12-30.wit',
      ]);
    });

    test('the file is renamed from .partial only after finish', () async {
      await phone.seed(2, withPhotos: 2);
      final plan = await phone.exporter.plan(PhotoChoice.compressed);
      final seen = <List<String>>[];
      await phone.exporter.run(
        plan,
        progress: (_, _) => seen.add(phone.cacheFiles('exports')),
      );
      // While running, only the partial file and staged photos exist.
      for (final files in seen.take(seen.length - 1)) {
        expect(files.where((f) => f.endsWith('.wit')), isEmpty);
      }
      expect(phone.cacheFiles('exports'), ['where-is-that-2026-12-30.wit']);
    });

    group('leaves no file in exports/ (FR-007, Jobs.partialFile)', () {
      setUp(() => phone.seed(4, withPhotos: 4));

      test('when cancelled', () async {
        final plan = await phone.exporter.plan(PhotoChoice.compressed);
        for (var at = 1; at <= plan.photoCount * 2 + 1; at++) {
          final cancel = CancelToken();
          await expectLater(
            phone.exporter.run(
              plan,
              cancel: cancel,
              progress: (done, _) {
                if (done == at) cancel.cancel();
              },
            ),
            throwsA(isA<ExportCancelled>()),
            reason: 'cancelled at step $at',
          );
          expect(phone.cacheFiles('exports'), isEmpty, reason: 'step $at');
        }
      });

      test('when the compressor fails', () async {
        phone.compressor.fail = true;
        final plan = await phone.exporter.plan(PhotoChoice.compressed);
        await expectLater(phone.exporter.run(plan), throwsA(anything));
        expect(phone.cacheFiles('exports'), isEmpty);
      });

      test('when space is short: estimate plus the 50 MB margin', () async {
        final plan = await phone.exporter.plan(PhotoChoice.original);
        phone.device.free = plan.estimatedBytes + spaceMargin - 1;
        await expectLater(
          phone.exporter.run(plan),
          throwsA(
            isA<NotEnoughSpace>().having(
              (e) => e.needed,
              'needed',
              plan.estimatedBytes + spaceMargin,
            ),
          ),
        );
        expect(phone.cacheFiles('exports'), isEmpty);
        phone.device.free = plan.estimatedBytes + spaceMargin;
        await phone.exporter.run(plan);
      });
    });

    test('the phone data is unchanged', () async {
      await phone.seed(4, withPhotos: 2);
      final before = await phone.state.export('d');
      final files = phone.photoFiles();
      await phone.exporter.run(
        await phone.exporter.plan(PhotoChoice.compressed),
      );
      final after = await phone.state.export('d');
      expect(after.items, before.items);
      expect(after.places, before.places);
      expect(phone.photoFiles(), files);
    });
  });
}

/// Makes [id]'s photo a compressed copy fetched from the cloud.
Future<void> _turnIntoCopy(
  BackupPhone phone,
  String id,
  List<int> bytes,
) async {
  final db = phone.db;
  final item = await (db.select(
    db.items,
  )..where((t) => t.id.equals(id))).getSingle();
  await phone.photos.remove(item.photoFile!);
  final name = await phone.photos.saveCopy(item.photoId!, bytes);
  await (db.update(db.items)..where((t) => t.id.equals(id))).write(
    ItemsCompanion(photoFile: Value(name), photoIsCopy: const Value(true)),
  );
  expect(
    sha256.convert(await phone.photos.photo(name).readAsBytes()),
    sha256.convert(bytes),
  );
}

/// An item from another phone, whose photo is not on this one.
Future<void> _recordWithoutFile(BackupPhone phone) => phone.state.apply(
  const Snapshot(
    device: 'other',
    writtenAt: 1,
    places: {},
    items: {
      'remote': ItemRecord(
        id: 'remote',
        createdAt: 1,
        photo: 'remote-photo',
        name: 'From B',
        nameAt: 1,
        placeAt: 1,
        deleted: false,
        deletedAt: 1,
      ),
    },
  ),
);
