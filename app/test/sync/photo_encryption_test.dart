import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/sync/encryption.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/fake_store.dart';
import '../support/jpeg.dart';
import 'photo_harness.dart';

/// User Story 1 on the photos (data-model.md, Rewrite.photos).
void main() {
  late PhotoPhone a;

  setUp(() {
    a = PhotoPhone();
    addTearDown(a.close);
  });

  Future<DataKey> switchOn(PhotoPhone phone) async {
    final pending = await phone.encryption.prepare('the passphrase of A');
    await phone.encryption.commit(pending);
    return pending.key;
  }

  test('in sealed mode a new photo is compressed, then sealed, without '
      'hash', () async {
    await a.connect();
    final key = await switchOn(a);
    final id = await a.record();
    await a.syncAll();
    final photoId = (await a.row(id)).photoId!;
    final stored = a.cloud.photos[photoId]!;
    expect(Seal.isSealed(stored.bytes), isTrue);
    expect(stored.keyId, key.id);
    expect(stored.sha256, isNull);
    expect(a.compressor.compressed, hasLength(1));
    final opened = CloudPhotoBlob.open(
      stored.bytes,
      KeyRing.empty.add(key),
      photoId,
    );
    expect(PhotoCheck.isWholeJpeg(opened), isTrue);
  });

  test(
    'plain photos are rewritten in place, keeping their creation time',
    () async {
      final ids = [await a.record(), await a.record(), await a.record()];
      await a.connect();
      await a.syncAll();
      final created = {
        for (final e in a.cloud.photos.entries) e.key: e.value.createdAt,
      };
      expect(a.cloud.photos.values.every((p) => p.keyId == null), isTrue);

      a.cloud.now = a.cloud.now.add(const Duration(hours: 1));
      final key = await switchOn(a);
      await a.syncAll();
      for (final id in ids) {
        final photoId = (await a.row(id)).photoId!;
        final stored = a.cloud.photos[photoId]!;
        expect(stored.keyId, key.id, reason: photoId);
        expect(Seal.isSealed(stored.bytes), isTrue);
        expect(stored.createdAt, created[photoId]);
      }
      expect(a.cloud.photos, hasLength(3));
      expect(
        a.compressor.compressed,
        hasLength(3),
        reason: 'no new compression',
      );
      expect(a.sync.status.value.toRewrite, 0);
      expect(a.encryption.status.value.rewriteLeft, 0);
    },
  );

  test('photos are rewritten one at a time, after sends and fetches', () async {
    await a.record();
    await a.connect();
    await a.syncAll();
    await switchOn(a);
    await a.record();
    a.cloud.calls.clear();
    await a.syncAll();
    final photoCalls = a.cloud.calls
        .where((c) => c.startsWith('writePhoto:') || c.startsWith('readPhoto:'))
        .toList();
    // The new photo is sent first, then the old one is read and rewritten.
    expect(photoCalls, hasLength(3));
    expect(photoCalls[0], startsWith('writePhoto:'));
    expect(photoCalls[1], startsWith('readPhoto:'));
    expect(photoCalls[2], 'writePhoto:${photoCalls[1].substring(10)}');
  });

  test('on mobile data with Wi-Fi only, state files are rewritten and photos '
      'wait', () async {
    await a.record();
    await a.connect();
    await a.syncAll();
    a.device.unmetered = false;
    await switchOn(a);
    await a.syncAll();
    final state = a.cloud.files.keys.singleWhere((n) => n.startsWith('state-'));
    expect(Seal.isSealed(a.cloud.files[state]!), isTrue);
    expect(a.cloud.photos.values.single.keyId, isNull);
    expect(a.sync.status.value.toRewrite, 1);
    expect(a.encryption.status.value.photosWaitingForWifi, isTrue);
    expect(a.encryption.status.value.rewriteLeft, 1);

    a.device.unmetered = true;
    await a.syncAll();
    expect(a.cloud.photos.values.single.keyId, isNotNull);
    expect(a.encryption.status.value.photosWaitingForWifi, isFalse);
    expect(a.encryption.status.value.rewriteLeft, 0);
  });

  test(
    'with photo backup off, photos already in the cloud are rewritten',
    () async {
      await a.record();
      await a.connect();
      await a.syncAll();
      await a.shared.setPhotoBackup(false);
      final key = await switchOn(a);
      await a.record();
      await a.syncAll();
      expect(a.cloud.photos, hasLength(1), reason: 'nothing new is sent');
      expect(a.cloud.photos.values.single.keyId, key.id);
    },
  );

  test('a photo sealed with an unknown key is never fetched, rewritten or '
      'counted as damaged', () async {
    final id = await a.record();
    await a.connect();
    await a.syncAll();
    final photoId = (await a.row(id)).photoId!;
    await switchOn(a);
    final stranger = DataKey.generate();
    final photo = CompressedPhoto.fromJpeg(fakeJpeg(8, 8));
    final bytes = CloudPhotoBlob.sealed(photo, stranger, photoId).bytes;
    a.cloud.photos[photoId] = StoredPhoto(
      bytes,
      null,
      a.cloud.now,
      keyId: stranger.id,
    );
    a.cloud.calls.clear();
    await a.syncAll();
    expect(a.cloud.photos[photoId]?.bytes, bytes);
    expect(a.cloud.calls, isNot(contains('readPhoto:$photoId')));
    expect(a.cloud.calls, isNot(contains('deletePhoto:$photoId')));
    expect(a.sync.status.value.problem, isNull);
    expect(a.sync.status.value.toRewrite, 0);
  });

  test('a phone holding the key fetches and opens sealed photos', () async {
    final id = await a.record();
    await a.connect();
    final key = await switchOn(a);
    await a.syncAll();

    final b = PhotoPhone(cloud: a.cloud);
    addTearDown(b.close);
    await b.connect();
    await b.vault.write(b.account.email, KeyRing.empty.add(key));
    await b.syncAll();
    final row = await b.row(id);
    expect(row.photoFile, isNotNull);
    expect(b.sync.status.value.problem, isNull);
  });

  test('the encryption mode is known before any photo moves', () async {
    await a.record();
    await a.connect();
    final key = await switchOn(a);
    // A photo pass on its own, before any sync of the state files.
    await a.sync.run();
    expect(a.cloud.photos.values.single.keyId, key.id);
    expect(a.encryption.mode, isA<SealedMode>());
  });
}
