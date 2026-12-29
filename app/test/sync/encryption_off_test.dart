import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/crypto.dart';
import 'photo_harness.dart';

/// User Story 5: switching encryption off (data-model.md, OffMarker).
void main() {
  const first = 'the passphrase of A';
  late PhotoPhone a;
  late PhotoPhone b;
  late String code;
  late KeyId k;

  Future<void> syncBoth([int rounds = 3]) async {
    for (var i = 0; i < rounds; i++) {
      await a.syncAll();
      await b.syncAll();
    }
  }

  setUp(() async {
    a = PhotoPhone();
    b = PhotoPhone(cloud: a.cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
    final drill = await a.record();
    await a.items.rename(drill, 'Drill');
    final saw = await b.record();
    await b.items.rename(saw, 'Saw');
    await a.connect();
    await b.connect();
    await syncBoth(1);
    final pending = await a.encryption.prepare(first);
    await a.encryption.commit(pending);
    code = pending.code.text;
    k = pending.key.id;
    await a.syncAll();
    await b.syncAll();
    await b.encryption.unlock(Passphrase(first));
    await syncBoth();
    expect(a.cloud.photos.values.every((p) => p.keyId == k), isTrue);
  });

  Iterable<String> names(String prefix) =>
      a.cloud.files.keys.where((n) => n.startsWith(prefix));

  Map<String, Object?> marker(KeyRing ring) {
    final name = offMarkerName(k);
    return Codec.decode(
      CloudBlob.open(a.cloud.files[name]!, ring, name, kind: SealKind.off),
    );
  }

  KeyEnvelope envelopeOf(String name) => KeyEnvelope.fromJson(
    Codec.decode(a.cloud.files[name]!),
    revision: KeyEnvelope.parseFileName(name)!.$2,
  );

  test('switching off needs the passphrase or the code, and writes off-K '
      'sealed with K', () async {
    final before = Map.of(a.cloud.files);
    await expectLater(
      a.encryption.switchOff(Passphrase('not the passphrase')),
      throwsA(isA<WrongSecret>()),
    );
    expect(a.cloud.files, before);

    final createdAt = envelopeOf(names('keys-').single).createdAt;
    await a.encryption.switchOff(RecoveryCode.parse(code));
    final name = offMarkerName(k);
    expect(a.cloud.files, contains(name));
    expect(Seal.keyIdOf(a.cloud.files[name]!), k);
    final json = marker(a.encryption.ring);
    expect(json['keyId'], k.text);
    expect(json['offAt']! as int, greaterThan(createdAt));
    expect(a.encryption.mode, isA<PlainMode>());
  });

  test('US5-3, SC-003: every file goes back to plain; B follows without '
      'asking; the envelopes go, off-K stays', () async {
    await a.encryption.switchOff(Passphrase(first));
    await syncBoth();

    expect(b.encryption.mode, isA<PlainMode>());
    expect(b.engine.status.value.problem, isNull);
    expect(a.encryption.status.value.rewriteLeft, 0);
    for (final name in names('state-')) {
      expect(Seal.isSealed(a.cloud.files[name]!), isFalse);
      expect(Codec.decode(a.cloud.files[name]!), isNotEmpty);
    }
    expect(a.cloud.photos, hasLength(2));
    for (final photo in a.cloud.photos.values) {
      expect(photo.keyId, isNull);
      expect(photo.sha256, isNotNull);
      expect(PhotoCheck.isWholeJpeg(photo.bytes), isTrue);
    }
    expect(names('keys-'), isEmpty);
    expect(names('off-'), [offMarkerName(k)]);

    await syncBoth();
    expect(names('off-'), [offMarkerName(k)], reason: 'the marker stays');
    final items = {
      for (final phone in [a, b])
        for (final i in await phone.items.watchRecent().first) i.name,
    };
    expect(items, {'Drill', 'Saw'});
  });

  group('an off marker is ignored when', () {
    Future<void> put(CloudBlob blob) async {
      await a.cloud.write(offMarkerName(k), blob);
      await a.syncAll();
      expect(a.encryption.mode, isA<SealedMode>());
    }

    final json = <String, Object?>{'keyId': '', 'offAt': 1 << 50};

    test('plain', () async {
      await put(CloudBlob.plain(Codec.encode({...json, 'keyId': k.text})));
    });

    test('sealed with another key', () async {
      await put(
        CloudBlob.sealed(
          Codec.encode({...json, 'keyId': k.text}),
          DataKey.generate(),
          offMarkerName(k),
          kind: SealKind.off,
        ),
      );
    });

    test('not later than the key', () async {
      final key = (a.encryption.mode! as SealedMode).key;
      await put(
        CloudBlob.sealed(
          Codec.encode({'keyId': k.text, 'offAt': 1}),
          key,
          offMarkerName(k),
          kind: SealKind.off,
        ),
      );
    });
  });

  test('a passphrase change written after the switch-off does not cancel '
      'it; the late revision is deleted', () async {
    final envelope = envelopeOf(names('keys-').single);
    final key = (a.encryption.mode! as SealedMode).key;
    await a.encryption.switchOff(Passphrase(first));
    await syncBoth();
    expect(names('keys-'), isEmpty);

    final late = await envelope.withPassphrase(
      key,
      Passphrase('a passphrase from C'),
      revision: envelope.revision + 1000000,
      kdf: const FastKdf(),
    );
    await a.cloud.write(
      late.fileName,
      CloudBlob.plain(Codec.encode(late.toJson())),
    );
    await syncBoth(1);
    expect(a.encryption.mode, isA<PlainMode>());
    expect(b.encryption.mode, isA<PlainMode>());
    expect(names('keys-'), isEmpty);
    for (final name in names('state-')) {
      expect(Seal.isSealed(a.cloud.files[name]!), isFalse);
    }
  });

  test('offline, switching off changes nothing', () async {
    final before = Map.of(a.cloud.files);
    a.cloud.failNext['list'] = CloudFailureKind.offline;
    await expectLater(
      a.encryption.switchOff(Passphrase(first)),
      throwsA(isA<CloudFailure>()),
    );
    a.cloud.failNext['write'] = CloudFailureKind.offline;
    await expectLater(
      a.encryption.switchOff(Passphrase(first)),
      throwsA(isA<CloudFailure>()),
    );
    expect(a.cloud.files, before);
    expect(a.encryption.mode, isA<SealedMode>());
  });

  test('off then on again: a new key and code; the other phone asks once; '
      'the old off-K goes', () async {
    await a.encryption.switchOff(Passphrase(first));
    await syncBoth();
    final pending = await a.encryption.prepare('a second passphrase');
    await a.encryption.commit(pending);
    expect(pending.key.id, isNot(k));
    expect(pending.code.text, isNot(code));
    await a.syncAll();

    await b.syncAll();
    expect(b.engine.status.value.problem, SyncProblem.passphraseNeeded);
    await b.encryption.unlock(Passphrase('a second passphrase'));
    await syncBoth();
    expect(b.engine.status.value.problem, isNull);
    expect(names('off-'), isEmpty);
    expect(a.cloud.files.keys.where((n) => n.contains(k.text)), isEmpty);
    expect(
      a.cloud.photos.values.every((p) => p.keyId == pending.key.id),
      isTrue,
    );
  });

  test('two phones switching on offline: the later key wins on both, and '
      'the loser asks for its passphrase', () async {
    await a.encryption.switchOff(Passphrase(first));
    await syncBoth();

    a.cloud.failNext['write'] = CloudFailureKind.offline;
    final fromA = await a.encryption.prepare('the passphrase of phone A');
    await a.encryption.commit(fromA);
    b.cloud.failNext['write'] = CloudFailureKind.offline;
    final fromB = await b.encryption.prepare('the passphrase of phone B');
    await b.encryption.commit(fromB);
    expect(await a.settings.pendingEnvelope(), isNotNull);
    expect(await b.settings.pendingEnvelope(), isNotNull);

    await syncBoth(1);
    await a.syncAll();
    final aWins = fromA.envelope.createdAt > fromB.envelope.createdAt;
    final (winner, loser, secret, lost) = aWins
        ? (a, b, 'the passphrase of phone A', fromB.key.id)
        : (b, a, 'the passphrase of phone B', fromA.key.id);
    expect(winner.encryption.mode, isA<SealedMode>());
    expect(loser.encryption.mode, isA<LockedMode>());
    expect(
      (loser.encryption.mode! as LockedMode).envelope.keyId,
      (winner.encryption.mode! as SealedMode).key.id,
    );

    await loser.encryption.unlock(Passphrase(secret));
    await syncBoth();
    expect(loser.engine.status.value.problem, isNull);
    expect(a.cloud.files.keys.where((n) => n.contains(lost.text)), isEmpty);
    expect(a.cloud.keyIds.values, isNot(contains(lost)));
    expect(a.cloud.photos.values.map((p) => p.keyId), isNot(contains(lost)));
  });
}
