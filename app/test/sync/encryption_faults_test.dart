import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/fake_store.dart';
import 'photo_harness.dart';

/// User Story 6: problems never cost data (SC-007).
void main() {
  const first = 'the passphrase of A';
  late PhotoPhone a;
  late PhotoPhone b;

  setUp(() async {
    a = PhotoPhone();
    b = PhotoPhone(cloud: a.cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
  });

  /// Names and photo files of [phone]'s items: what the owner sees.
  Future<Map<String, String?>> local(PhotoPhone phone) async => {
    for (final item in await phone.items.watchRecent().first)
      '${item.name}': (await phone.row(item.id)).photoFile,
  };

  /// Every state file and photo in the cloud opens with [ring].
  void expectReadable(KeyRing ring) {
    for (final MapEntry(:key, :value) in a.cloud.files.entries) {
      if (!key.startsWith('state-')) continue;
      expect(
        () => Codec.decode(CloudBlob.open(value, ring, key)),
        returnsNormally,
        reason: key,
      );
    }
    for (final MapEntry(:key, :value) in a.cloud.photos.entries) {
      final bytes = CloudPhotoBlob.open(value.bytes, ring, key);
      expect(PhotoCheck.isWholeJpeg(bytes), isTrue, reason: key);
    }
  }

  Future<void> withPhotos(int count) async {
    for (var i = 0; i < count; i++) {
      final id = await a.record();
      await a.items.rename(id, 'Item $i');
    }
    await a.connect();
    await a.syncAll();
  }

  Future<DataKey> switchOn() async {
    final pending = await a.encryption.prepare(first);
    await a.encryption.commit(pending);
    return pending.key;
  }

  int sealedPhotos() =>
      a.cloud.photos.values.where((p) => p.keyId != null).length;

  test('US6-1: a cut mid-rewrite leaves every file readable; the next sync '
      'finishes', () async {
    await withPhotos(6);
    final before = await local(a);
    final key = await switchOn();
    final ring = KeyRing.empty.add(key);

    a.cloud.photoWritesBeforeCut = 2;
    await a.syncAll();
    expect(sealedPhotos(), 2);
    expectReadable(ring);
    expect(a.encryption.status.value.rewriteLeft, greaterThan(0));

    await a.syncAll();
    expect(sealedPhotos(), 6);
    expect(a.encryption.status.value.rewriteLeft, 0);
    expectReadable(ring);
    expect(await local(a), before);
  });

  test('US6-2: a cut while switching off leaves every file readable; the '
      'next sync finishes', () async {
    await withPhotos(6);
    final before = await local(a);
    final key = await switchOn();
    await a.syncAll();
    await a.syncAll();
    expect(sealedPhotos(), 6);

    await a.encryption.switchOff(Passphrase(first));
    a.cloud.photoWritesBeforeCut = 3;
    await a.syncAll();
    expect(sealedPhotos(), 3);
    expectReadable(KeyRing.empty.add(key));

    await a.syncAll();
    await a.syncAll();
    expect(sealedPhotos(), 0);
    expect(a.cloud.files.keys.where((n) => n.startsWith('keys-')), isEmpty);
    expectReadable(KeyRing.empty);
    expect(await local(a), before);
  });

  test('Drive full mid-rewrite: the rewrite stops, the problem shows, the '
      'files stay readable', () async {
    await withPhotos(3);
    final before = await local(a);
    final key = await switchOn();
    a.cloud.photoSpaceLeft = 0;
    await a.syncAll();
    expect(a.sync.status.value.problem, PhotoProblem.driveFull);
    expect(sealedPhotos(), 0);
    expectReadable(KeyRing.empty.add(key));
    expect(await local(a), before);
  });

  group('damaged sealed files', () {
    late DataKey key;

    setUp(() async {
      await withPhotos(1);
      key = await switchOn();
      await a.syncAll();
      await b.connect();
      await b.vault.write(b.account.email, KeyRing.empty.add(key));
    });

    test('US6-3: a damaged state file is reported and never merged', () async {
      final id = await b.record();
      await b.items.rename(id, 'Saw');
      await b.syncAll();
      final name = 'state-${await b.settings.deviceId()}.json.gz';
      expect(Seal.isSealed(a.cloud.files[name]!), isTrue);
      final before = await local(a);

      a.cloud.damaged.add(name);
      await a.syncAll();
      expect(a.engine.status.value.problem, SyncProblem.damagedFile);
      expect(await local(a), before);
    });

    test('US6-3: a damaged photo is reported and never shown', () async {
      // Damaged in the cloud: the listed checksum matches, the tag fails.
      final photoId = a.cloud.photos.keys.single;
      final stored = a.cloud.photos[photoId]!;
      final bytes = Uint8List.fromList(stored.bytes);
      bytes[bytes.length - 20] ^= 1;
      a.cloud.photos[photoId] = StoredPhoto(
        bytes,
        stored.sha256,
        stored.createdAt,
        keyId: stored.keyId,
      );
      await b.syncAll();
      expect(b.sync.status.value.problem, PhotoProblem.damagedPhoto);
      final items = await b.items.watchRecent().first;
      expect((await b.row(items.single.id)).photoFile, isNull);
    });
  });

  test('an older sealed copy put back undoes nothing', () async {
    await withPhotos(0);
    final key = await switchOn();
    await a.syncAll();
    await b.connect();
    await b.vault.write(b.account.email, KeyRing.empty.add(key));
    final id = await b.record();
    await b.items.rename(id, 'Saw');
    await b.syncAll();
    final name = 'state-${await b.settings.deviceId()}.json.gz';
    final older = Uint8List.fromList(a.cloud.files[name]!);
    await a.syncAll();

    await b.items.rename(id, 'Long saw');
    await b.syncAll();
    await a.syncAll();
    expect((await local(a)).keys, contains('Long saw'));

    a.cloud.files[name] = older;
    await a.syncAll();
    expect((await local(a)).keys, contains('Long saw'));
    expect((await local(a)).keys, isNot(contains('Saw')));
  });

  test('a vault that cannot be read makes the phone locked and wipes '
      'nothing', () async {
    await withPhotos(1);
    await switchOn();
    await a.syncAll();
    final files = Map.of(a.cloud.files);
    final photos = Map.of(a.cloud.photos);
    final before = await local(a);
    final ring = a.vault.rings[a.account.email];

    a.vault.failReads = true;
    await a.syncAll();
    expect(a.encryption.mode, isA<LockedMode>());
    expect(a.engine.status.value.problem, SyncProblem.passphraseNeeded);
    expect(a.vault.rings[a.account.email], same(ring));
    expect(a.cloud.files, files);
    expect(a.cloud.photos, photos);
    expect(await local(a), before);

    a.vault.failReads = false;
    await a.syncAll();
    expect(a.encryption.mode, isA<SealedMode>());
    expect(a.engine.status.value.problem, isNull);
  });
}
