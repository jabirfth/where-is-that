import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/encryption.dart';

import 'photo_harness.dart';

/// User Story 3, scenario 3 (FR-009): the owner has neither the passphrase
/// nor the code, and starts a new cloud copy.
void main() {
  late PhotoPhone a;
  late PhotoPhone c;

  setUp(() async {
    a = PhotoPhone();
    c = PhotoPhone(cloud: a.cloud, start: DateTime.utc(2026, 12, 21, 12, 9));
    addTearDown(a.close);
    addTearDown(c.close);
  });

  Future<Set<String?>> names(PhotoPhone phone) async =>
      (await phone.items.watchRecent().first).map((i) => i.name).toSet();

  /// A holds K, its items and photos sealed with K; C is locked.
  Future<KeyId> encrypted() async {
    final id = await a.record();
    await a.items.rename(id, 'Drill');
    await a.connect();
    final pending = await a.encryption.prepare('the passphrase of A');
    await a.encryption.commit(pending);
    await a.syncAll();
    await a.syncAll();
    final cId = await c.record();
    await c.items.rename(cId, 'Saw');
    await c.connect();
    await c.syncAll();
    expect(c.encryption.mode, isA<LockedMode>());
    return pending.key.id;
  }

  Iterable<KeyId?> stateKeys(PhotoPhone phone) => [
    for (final MapEntry(:key, :value) in phone.cloud.files.entries)
      if (key.startsWith('state-'))
        Seal.isSealed(value) ? Seal.keyIdOf(value) : null,
  ];

  test('start over writes the new envelope and deletes every file of the '
      'old key, photos included', () async {
    final old = await encrypted();
    final pending = await c.encryption.startOver('a brand new passphrase');
    await c.encryption.commit(pending);
    final k2 = pending.key.id;

    final files = a.cloud.files.keys;
    expect(files, contains(pending.envelope.fileName));
    expect(files.where((n) => n.contains(old.text)), isEmpty);
    expect(stateKeys(c), isNot(contains(old)));
    expect(a.cloud.photos.values.where((p) => p.keyId == old), isEmpty);
    expect(c.encryption.mode, isA<SealedMode>());

    await c.syncAll();
    expect(stateKeys(c), everyElement(k2));
    expect(await names(c), contains('Saw'));
    expect(c.engine.status.value.problem, isNull);
  });

  test('the other phone becomes locked with the new key and, once '
      'unlocked, sends its items again', () async {
    await encrypted();
    final pending = await c.encryption.startOver('a brand new passphrase');
    await c.encryption.commit(pending);
    await c.syncAll();

    await a.syncAll();
    expect(a.encryption.mode, isA<LockedMode>());
    expect(a.engine.status.value.problem, SyncProblem.passphraseNeeded);
    expect((a.encryption.mode! as LockedMode).envelope.keyId, pending.key.id);

    await a.encryption.unlock(Passphrase('a brand new passphrase'));
    await a.syncAll();
    await c.syncAll();
    expect(await names(c), containsAll(['Drill', 'Saw']));
    expect(await names(a), containsAll(['Drill', 'Saw']));
  });

  test('offline, start over deletes nothing', () async {
    await encrypted();
    final before = Map.of(a.cloud.files);
    final photos = Map.of(a.cloud.photos);
    final pending = await c.encryption.startOver('a brand new passphrase');
    a.cloud.failNext['list'] = CloudFailureKind.offline;
    a.cloud.failNext['write'] = CloudFailureKind.offline;
    await expectLater(
      c.encryption.commit(pending),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.kind,
          'kind',
          CloudFailureKind.offline,
        ),
      ),
    );
    expect(a.cloud.files, before);
    expect(a.cloud.photos, photos);
    expect(c.vault.writes, isEmpty);
    expect(c.encryption.mode, isA<LockedMode>());
  });

  test('start over refuses a weak passphrase', () async {
    await encrypted();
    expect(
      () => c.encryption.startOver('short'),
      throwsA(isA<WeakPassphrase>()),
    );
  });
}
