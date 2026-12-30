import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/fake_store.dart';
import '../support/jpeg.dart';
import '../support/phone.dart';

/// User Story 1 on the state files (data-model.md, Rewrite.stateFiles,
/// Rewrite.envelopes, Rewrite.keyRing).
void main() {
  late FakeStore cloud;
  late Phone a;
  late Phone b;

  setUp(() async {
    cloud = FakeStore();
    a = Phone(cloud);
    b = Phone(cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
  });

  Future<String> named(Phone phone, String name) async {
    final id = await phone.items.record(PickedPhoto('/$name.jpg'));
    await phone.items.rename(id, name);
    return id;
  }

  String own(Phone phone) => cloud.files.keys.firstWhere(
    (n) => n.startsWith('state-') && cloud.blobWrites.any((w) => w.$1 == n),
  );

  Future<String> ownName(Phone phone) async =>
      'state-${await phone.settings.deviceId()}.json.gz';

  test('the engine writes a pending envelope before listing', () async {
    await a.engine.connect();
    final pending = await a.encryption.prepare('the passphrase of A');
    cloud.failNext['write'] = CloudFailureKind.offline;
    await a.encryption.commit(pending);
    cloud.calls.clear();
    await a.engine.syncOnce();
    final write = cloud.calls.indexOf('write:${pending.envelope.fileName}');
    expect(write, isNot(-1));
    expect(write, lessThan(cloud.calls.indexOf('list')));
    expect(a.encryption.mode, isA<SealedMode>());
  });

  test(
    'a phone whose pending envelope cannot be written writes nothing',
    () async {
      await named(a, 'Drill');
      await a.engine.connect();
      final before = Map.of(cloud.files);
      final pending = await a.encryption.prepare('the passphrase of A');
      cloud.failNext['write'] = CloudFailureKind.offline;
      await a.encryption.commit(pending);
      await a.items.rename(
        (await a.items.watchRecent().first).single.id,
        'Hammer',
      );
      cloud.failNext['write'] = CloudFailureKind.offline;
      await a.engine.syncOnce();
      expect(cloud.files, before, reason: 'no plain file while a key waits');
    },
  );

  test('in sealed mode the own file is rewritten sealed, unchanged data '
      'included', () async {
    await named(a, 'Drill');
    await a.engine.connect();
    final name = await ownName(a);
    expect(Seal.isSealed(cloud.files[name]!), isFalse);

    await a.switchOn();
    await a.engine.syncOnce();
    expect(Seal.isSealed(cloud.files[name]!), isTrue);
    final key = (a.encryption.mode! as SealedMode).key;
    expect(cloud.keyIds[name], key.id);
    expect(await a.settings.uploadedHash(), startsWith('${key.id.text}:'));
  });

  test('the own file is written again when missing', () async {
    await named(a, 'Drill');
    await a.engine.connect();
    final name = await ownName(a);
    cloud.files.remove(name);
    await a.engine.syncOnce();
    expect(cloud.files, contains(name));
  });

  test("another phone's plain file is merged, then deleted", () async {
    await a.engine.connect();
    await named(b, 'Saw');
    await b.engine.connect();
    final bName = await ownName(b);
    expect(cloud.files, contains(bName));

    await a.switchOn();
    await a.engine.syncOnce();
    expect(cloud.files, isNot(contains(bName)));
    final names = (await a.items.watchRecent().first).map((i) => i.name);
    expect(names, contains('Saw'));
    expect(a.encryption.status.value.rewriteLeft, 0);
  });

  test('a state file sealed with an unknown key is not merged, not '
      'damaged, and deleted as out of form', () async {
    await a.engine.connect();
    await a.switchOn();
    final stranger = DataKey.generate();
    const name = 'state-stranger.json.gz';
    cloud.files[name] = CloudBlob.sealed(
      Codec.encode({'format': 1, 'device': 'stranger', 'items': {}}),
      stranger,
      name,
    ).bytes;
    cloud.keyIds[name] = stranger.id;
    await a.engine.syncOnce();
    expect(a.engine.current.problem, isNull);
    expect(cloud.files, isNot(contains(name)));
  });

  test('envelopes and markers of other keys, and older revisions, are '
      'deleted', () async {
    await a.engine.connect();
    final (old, oldKey, _) = await KeyEnvelope.create(
      Passphrase('an older passphrase'),
      stamp: 1,
      kdf: a.kdf,
    );
    cloud.files[old.fileName] = Codec.encode(old.toJson()).bytes;
    cloud.files[offMarkerName(oldKey.id)] = Codec.encode({'x': 1}).bytes;
    await a.switchOn();
    await a.engine.syncOnce();
    final key = (a.encryption.mode! as SealedMode).key;
    final envelope = cloud.files.keys.singleWhere((n) => n.startsWith('keys-'));
    expect(envelope, startsWith('keys-${key.id.text}-'));
    expect(cloud.files.keys.where((n) => n.startsWith('off-')), isEmpty);

    // A cut passphrase change leaves two revisions: the older one goes.
    final current = KeyEnvelope.fromJson(
      Codec.decode(cloud.files[envelope]!),
      revision: KeyEnvelope.parseFileName(envelope)!.$2,
    );
    final revised = await current.withPassphrase(
      key,
      Passphrase('a newer passphrase'),
      revision: current.revision + 10,
      kdf: a.kdf,
    );
    cloud.files[revised.fileName] = Codec.encode(revised.toJson()).bytes;
    await a.engine.syncOnce();
    expect(cloud.files.keys.where((n) => n.startsWith('keys-')), [
      revised.fileName,
    ]);
  });

  test(
    'after the rewrite, a sync with no change uploads nothing (FR-015)',
    () async {
      await named(a, 'Drill');
      await a.engine.connect();
      await a.switchOn();
      await a.engine.syncOnce();
      final writes = cloud.writes.length;
      await a.engine.syncOnce();
      await a.engine.syncOnce();
      expect(cloud.writes.length, writes);
    },
  );

  test(
    'a key no file uses is dropped from the ring; a used one is kept',
    () async {
      await a.engine.connect();
      final old = DataKey.generate();
      await a.vault.write(a.account.email, KeyRing.empty.add(old));
      // A photo still sealed with the old key: the key must stay.
      final photo = CompressedPhoto.fromJpeg(fakeJpeg(8, 8));
      cloud.photos['p1'] = StoredPhoto(
        CloudPhotoBlob.sealed(photo, old, 'p1').bytes,
        null,
        cloud.now,
        keyId: old.id,
      );
      await a.switchOn();
      await a.engine.syncOnce();
      expect((await a.vault.read(a.account.email)).byId(old.id), isNotNull);
      expect(a.encryption.status.value.rewriteLeft, 1);

      cloud.photos.remove('p1');
      await a.engine.syncOnce();
      final ring = await a.vault.read(a.account.email);
      expect(ring.byId(old.id), isNull);
      expect(ring.current, isNotNull);
    },
  );

  test('1,000 items: the state rewrite ends within a minute (SC-005), '
      'and sealing adds at most 1% or 64 bytes (SC-006)', () async {
    for (var i = 0; i < 1000; i++) {
      await a.items.record(PickedPhoto('/p$i.jpg'));
    }
    await a.engine.connect();
    final name = await ownName(a);
    final plainSize = cloud.files[name]!.length;
    await a.switchOn();
    final watch = Stopwatch()..start();
    await a.engine.syncOnce();
    watch.stop();
    expect(watch.elapsed, lessThan(const Duration(minutes: 1)));
    final sealedSize = cloud.files[name]!.length;
    final allowed = plainSize ~/ 100 > 64 ? plainSize ~/ 100 : 64;
    expect(sealedSize - plainSize, lessThanOrEqualTo(allowed));
    expect(own(a), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
