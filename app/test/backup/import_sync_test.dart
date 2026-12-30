import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/importer.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/photo_codec.dart';
import 'package:whereisthat/sync/sync_state.dart';

import '../support/crypto.dart';
import '../support/jpeg.dart';
import '../sync/photo_harness.dart';
import 'backup_harness.dart';

/// FR-014, data-model.md ImportRules.sync and ImportRules.photos.
void main() {
  late BackupPhone a;
  late PhotoPhone b;
  late Directory cache;
  late Importer importer;
  late List<String> ids;

  setUp(() async {
    a = BackupPhone();
    ids = await a.seedFast(4, placeCount: 10, withPhotos: 2);
    b = PhotoPhone(start: DateTime.utc(2027, 1, 5));
    cache = Directory.systemTemp.createTempSync('import_sync_');
    importer = Importer(
      SyncState(b.db, b.stamps),
      b.photos,
      b.engine,
      b.device,
      cache,
      kdf: const FastKdf(),
    );
  });
  tearDown(() async {
    await b.syncAll();
    await a.close();
    await b.close();
    cache.deleteSync(recursive: true);
  });

  Future<File> exportA() async =>
      a.exporter.run(await a.exporter.plan(PhotoChoice.compressed));

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('an import started during a sync waits for it', () async {
    await b.connect(photoBackup: false);
    final plan = await importer.read(await exportA());
    final hold = b.cloud.holdList = Completer<void>();
    final sync = b.engine.syncOnce();
    await settle();
    var applied = false;
    final import = importer.apply(plan).then((_) => applied = true);
    await settle();
    expect(applied, isFalse);
    expect(await b.items.watchItem(ids[0]).first, isNull);
    b.cloud.holdList = null;
    hold.complete();
    await sync;
    await import;
    expect(await b.items.watchItem(ids[0]).first, isNotNull);
  });

  test(
    'afterwards one sync uploads the imported records, compressed',
    () async {
      await b.connect(photoBackup: false);
      await b.syncAll();
      final writes = b.cloud.writes.length;
      await importer.apply(await importer.read(await exportA()));
      await b.syncAll();
      expect(b.cloud.writes.length, writes + 1);
      final (name, blob) = b.cloud.writes.last;
      expect(name, startsWith('state-'));
      final uploaded = Codec.decode(blob.bytes);
      final items = [
        for (final i in uploaded['items']! as List) (i as Map)['id'],
      ];
      expect(items, containsAll(ids));
    },
  );

  test('sealed when encryption is on', () async {
    await b.connect(photoBackup: false);
    await b.syncAll();
    final pending = await b.encryption.prepare('the passphrase of B');
    await b.encryption.commit(pending);
    await b.syncAll();
    await importer.apply(await importer.read(await exportA()));
    await b.syncAll();
    final stored = b.cloud.files.entries
        .where((e) => e.key.startsWith('state-'))
        .single
        .value;
    expect(Seal.isSealed(stored), isTrue);
    expect(
      latin1.decode(stored, allowInvalid: true),
      isNot(contains('Item a')),
    );
  });

  test('with photo backup on, only photos the cloud lacks are sent', () async {
    await b.connect();
    // The cloud already holds the first photo, from an earlier backup.
    final held = CompressedPhoto.fromJpeg(fakeJpeg(1600, 1200, seed: 77));
    await b.cloud.writePhoto('a-photo0', CloudPhotoBlob.plain(held));
    await b.syncAll();
    b.cloud.calls.clear();

    await importer.apply(await importer.read(await exportA()));
    await b.syncAll();
    final sent = b.cloud.calls.where((c) => c.startsWith('writePhoto:'));
    expect(sent, ['writePhoto:a-photo1']);
    // Imported photos are the phone's own.
    for (final id in ids.take(2)) {
      expect((await b.row(id)).photoIsCopy, isFalse);
      expect((await b.row(id)).photoFile, isNotNull);
    }
  });
}
