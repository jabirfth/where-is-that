import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/crypto.dart';
import '../support/fake_store.dart';
import '../support/phone.dart';

/// User Story 4: change the passphrase or get a new recovery code.
void main() {
  const first = 'the passphrase of A';
  const second = 'a second passphrase';
  late FakeStore cloud;
  late Phone a;
  late Phone b;
  late String code;

  setUp(() async {
    cloud = FakeStore();
    a = Phone(cloud);
    b = Phone(cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
    await a.engine.connect();
    await b.engine.connect();
    code = await a.switchOn(first);
    await a.engine.syncOnce();
    await b.engine.syncOnce();
    await b.encryption.unlock(Passphrase(first));
    await PhoneEncryption.syncAll([a, b]);
  });

  List<String> envelopes() =>
      cloud.files.keys.where((n) => n.startsWith('keys-')).toList();

  KeyEnvelope read(String name) => KeyEnvelope.fromJson(
    Codec.decode(cloud.files[name]!),
    revision: KeyEnvelope.parseFileName(name)!.$2,
  );

  Future<void> expectOpens(KeyEnvelope envelope, Secret secret) async {
    final key = await envelope.unlock(secret, const FastKdf());
    expect(key.id, envelope.keyId);
  }

  test('the current passphrase or the code changes the passphrase; a new '
      'revision keeps createdAt and replaces the old one', () async {
    final old = read(envelopes().single);
    await a.encryption.changePassphrase(Passphrase(first), second);
    final now = read(envelopes().single);
    expect(now.keyId, old.keyId);
    expect(now.createdAt, old.createdAt);
    expect(now.revision, greaterThan(old.revision));
    await expectOpens(now, Passphrase(second));
    await expectLater(
      now.unlock(Passphrase(first), const FastKdf()),
      throwsA(isA<WrongSecret>()),
    );
    await expectOpens(now, RecoveryCode.parse(code));

    await a.encryption.changePassphrase(
      RecoveryCode.parse(code),
      'a third passphrase',
    );
    await expectOpens(
      read(envelopes().single),
      Passphrase('a third passphrase'),
    );
  });

  test('a wrong current secret changes nothing', () async {
    final before = Map.of(cloud.files);
    await expectLater(
      a.encryption.changePassphrase(Passphrase('not the passphrase'), second),
      throwsA(isA<WrongSecret>()),
    );
    await expectLater(
      a.encryption.changePassphrase(Passphrase(first), 'too short'),
      throwsA(isA<WeakPassphrase>()),
    );
    expect(cloud.files, before);
  });

  test('checkSecret opens the current envelope and writes nothing', () async {
    final before = Map.of(cloud.files);
    await a.encryption.checkSecret(Passphrase(first));
    await a.encryption.checkSecret(RecoveryCode.parse(code));
    await expectLater(
      a.encryption.checkSecret(Passphrase('not the passphrase')),
      throwsA(isA<WrongSecret>()),
    );
    expect(cloud.files, before);
  });

  test('offline, nothing changes', () async {
    final before = Map.of(cloud.files);
    final writes = a.vault.writes.length;
    cloud.failNext['list'] = CloudFailureKind.offline;
    await expectLater(
      a.encryption.changePassphrase(Passphrase(first), second),
      throwsA(isA<CloudFailure>()),
    );
    cloud.failNext['list'] = CloudFailureKind.offline;
    await expectLater(
      a.encryption.newRecoveryCode(first),
      throwsA(isA<CloudFailure>()),
    );
    cloud.failNext['write'] = CloudFailureKind.offline;
    await expectLater(
      a.encryption.changePassphrase(Passphrase(first), second),
      throwsA(isA<CloudFailure>()),
    );
    expect(cloud.files, before);
    expect(a.vault.writes, hasLength(writes));
  });

  test('a new recovery code needs the passphrase; the old code stops '
      'working', () async {
    await expectLater(
      a.encryption.newRecoveryCode(code),
      throwsA(isA<WrongSecret>()),
    );
    final fresh = await a.encryption.newRecoveryCode(first);
    expect(fresh.text, isNot(code));
    final envelope = read(envelopes().single);
    await expectOpens(envelope, fresh);
    await expectOpens(envelope, Passphrase(first));
    await expectLater(
      envelope.unlock(RecoveryCode.parse(code), const FastKdf()),
      throwsA(isA<WrongSecret>()),
    );
  });

  test(
    'US4-3: a reinstalled phone needs the new secret; B never asks',
    () async {
      await a.encryption.changePassphrase(Passphrase(first), second);
      await PhoneEncryption.syncAll([a, b]);
      expect(b.engine.status.value.problem, isNull);
      expect(b.encryption.mode, isA<SealedMode>());

      final c = Phone(cloud, start: DateTime.utc(2026, 12, 21, 12, 9));
      addTearDown(c.close);
      await c.engine.connect();
      expect(c.engine.status.value.problem, SyncProblem.passphraseNeeded);
      await expectLater(
        c.encryption.unlock(Passphrase(first)),
        throwsA(isA<WrongSecret>()),
      );
      await c.encryption.unlock(Passphrase(second));
      expect(c.encryption.mode, isA<SealedMode>());
    },
  );

  test('a cut between the write and the delete leaves two revisions of the '
      'same key; the next sync tidies', () async {
    final old = envelopes().single;
    cloud.failNext['delete'] = CloudFailureKind.offline;
    await a.encryption.changePassphrase(Passphrase(first), second);
    expect(envelopes(), hasLength(2));
    final newer = envelopes().firstWhere((n) => n != old);
    await expectOpens(read(old), Passphrase(first));
    await expectOpens(read(newer), Passphrase(second));
    expect(read(old).keyId, read(newer).keyId);

    await a.engine.syncOnce();
    expect(envelopes(), [newer]);
  });
}
