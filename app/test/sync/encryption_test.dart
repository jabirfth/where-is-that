import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/crypto.dart';
import '../support/fake_account.dart';
import '../support/fake_store.dart';
import '../support/fakes.dart';
import '../support/test_database.dart';

const email = 'owner@example.com';
const kdf = FastKdf();

/// Puts an envelope of a new key in [cloud]; returns its key and code.
Future<(KeyEnvelope, DataKey, RecoveryCode)> plantEnvelope(
  FakeStore cloud, {
  required int createdAt,
  String passphrase = 'the right passphrase',
}) async {
  final made = await KeyEnvelope.create(
    Passphrase(passphrase),
    stamp: createdAt,
    kdf: kdf,
  );
  cloud.files[made.$1.fileName] = Codec.encode(made.$1.toJson()).bytes;
  return made;
}

void plantOffMarker(FakeStore cloud, DataKey key, {required int offAt}) {
  final name = offMarkerName(key.id);
  cloud.files[name] = CloudBlob.sealed(
    Codec.encode({'keyId': key.id.text, 'offAt': offAt}),
    key,
    name,
    kind: SealKind.off,
  ).bytes;
}

void main() {
  late AppDatabase db;
  late FakeStore cloud;
  late FakeAccount account;
  late FakeKeyVault vault;
  late LocalSettingsStore settings;
  late Encryption encryption;
  late int syncs;

  setUp(() async {
    db = testDatabase();
    addTearDown(db.close);
    cloud = FakeStore();
    account = FakeAccount(store: cloud)..signedIn = true;
    vault = FakeKeyVault();
    settings = LocalSettingsStore(db);
    await settings.setAccount(email);
    syncs = 0;
    encryption = Encryption(
      db: db,
      vault: vault,
      kdf: kdf,
      stamps: StampClock(() => DateTime.utc(2026, 12, 29)),
      account: account,
    )..onChanged = () async => syncs++;
    addTearDown(encryption.dispose);
  });

  Future<AccountMode> resolve() async =>
      encryption.resolve(cloud, await cloud.list());

  group('resolve (data-model.md, AccountMode)', () {
    test('no envelope: plain', () async {
      expect(await resolve(), isA<PlainMode>());
      expect(encryption.status.value.mode, ModeKind.plain);
      expect(encryption.status.value.holdsKey, isFalse);
    });

    test('an envelope whose key this phone holds: sealed', () async {
      final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
      await vault.write(email, KeyRing.empty.add(key));
      final mode = await resolve();
      expect(mode, isA<SealedMode>());
      expect((mode as SealedMode).key.id, key.id);
      expect(encryption.status.value.holdsKey, isTrue);
    });

    test('an envelope whose key this phone lacks: locked', () async {
      final (envelope, _, _) = await plantEnvelope(cloud, createdAt: 100);
      final mode = await resolve();
      expect(mode, isA<LockedMode>());
      expect((mode as LockedMode).envelope.keyId, envelope.keyId);
      expect(encryption.status.value.mode, ModeKind.locked);
    });

    test('the key with the latest createdAt is current', () async {
      final (_, older, _) = await plantEnvelope(cloud, createdAt: 100);
      final (_, newer, _) = await plantEnvelope(cloud, createdAt: 200);
      await vault.write(email, KeyRing.empty.add(older));
      final mode = await resolve();
      expect(mode, isA<LockedMode>());
      expect((mode as LockedMode).envelope.keyId, newer.id);

      await vault.write(email, KeyRing.empty.add(older).add(newer));
      expect((await resolve() as SealedMode).key.id, newer.id);
    });

    test('a later revision does not outrank a later key', () async {
      final (envelope, older, _) = await plantEnvelope(cloud, createdAt: 100);
      final (_, newer, _) = await plantEnvelope(cloud, createdAt: 200);
      final revised = await envelope.withPassphrase(
        older,
        Passphrase('a revised passphrase'),
        revision: 900,
        kdf: kdf,
      );
      cloud.files[revised.fileName] = Codec.encode(revised.toJson()).bytes;
      await vault.write(email, KeyRing.empty.add(older).add(newer));
      expect((await resolve() as SealedMode).key.id, newer.id);
    });

    test('of two revisions of one key, the highest is used', () async {
      final (envelope, key, _) = await plantEnvelope(cloud, createdAt: 100);
      final revised = await envelope.withPassphrase(
        key,
        Passphrase('a revised passphrase'),
        revision: 300,
        kdf: kdf,
      );
      cloud.files[revised.fileName] = Codec.encode(revised.toJson()).bytes;
      final mode = await resolve() as LockedMode;
      expect(mode.envelope.revision, 300);
    });

    test('a valid off marker makes the account plain', () async {
      final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
      plantOffMarker(cloud, key, offAt: 150);
      await vault.write(email, KeyRing.empty.add(key));
      expect(await resolve(), isA<PlainMode>());
    });

    test('an off marker older than its envelope is ignored', () async {
      final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
      plantOffMarker(cloud, key, offAt: 100);
      await vault.write(email, KeyRing.empty.add(key));
      expect(await resolve(), isA<SealedMode>());
    });

    test('a plain or foreign off marker is ignored', () async {
      final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
      await vault.write(email, KeyRing.empty.add(key));
      cloud.files[offMarkerName(key.id)] = Codec.encode({
        'keyId': key.id.text,
        'offAt': 999,
      }).bytes;
      expect(await resolve(), isA<SealedMode>());

      final other = DataKey(key.id, randomBytes(32));
      plantOffMarker(cloud, other, offAt: 999);
      expect(await resolve(), isA<SealedMode>());
    });

    test('a phone without the key cannot read the marker: locked', () async {
      final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
      plantOffMarker(cloud, key, offAt: 150);
      expect(await resolve(), isA<LockedMode>());
    });

    test('a damaged envelope is ignored', () async {
      final (envelope, key, _) = await plantEnvelope(cloud, createdAt: 100);
      cloud.files[envelope.fileName] = Codec.encode({'format': 9}).bytes;
      await vault.write(email, KeyRing.empty.add(key));
      expect(await resolve(), isA<PlainMode>());
    });

    test(
      'sealed marks the key current in the vault; plain clears it',
      () async {
        final (_, key, _) = await plantEnvelope(cloud, createdAt: 100);
        await vault.write(email, KeyRing.empty.add(key).withoutCurrent());
        await resolve();
        expect((await vault.read(email)).current?.id, key.id);

        plantOffMarker(cloud, key, offAt: 150);
        await resolve();
        final ring = await vault.read(email);
        expect(ring.current, isNull);
        expect(ring.byId(key.id), isNotNull, reason: 'kept to open old files');
      },
    );
  });

  group('switch on (US1)', () {
    test('a weak passphrase is refused and nothing is written', () async {
      await expectLater(
        encryption.prepare('too short'),
        throwsA(isA<WeakPassphrase>()),
      );
      expect(cloud.files, isEmpty);
      expect(vault.writes, isEmpty);
    });

    test(
      'prepare writes nothing; dropping it changes nothing (US1-6)',
      () async {
        final pending = await encryption.prepare('a good long passphrase');
        expect(pending.code.text, hasLength(32));
        expect(cloud.files, isEmpty);
        expect(cloud.calls, isEmpty);
        expect(vault.writes, isEmpty);
        expect(syncs, 0);
      },
    );

    test('commit writes the envelope, stores the key, then syncs', () async {
      final pending = await encryption.prepare('a good long passphrase');
      await encryption.commit(pending);
      final name = pending.envelope.fileName;
      expect(cloud.files.keys, [name]);
      final json = Codec.decode(cloud.files[name]!);
      expect(json['keyId'], pending.key.id.text);
      expect((await vault.read(email)).current?.id, pending.key.id);
      expect(syncs, 1);
      expect(await resolve(), isA<SealedMode>());
      expect(await settings.pendingEnvelope(), isNull);
    });

    test('commit while offline keeps the envelope pending', () async {
      final pending = await encryption.prepare('a good long passphrase');
      cloud.failNext['write'] = CloudFailureKind.offline;
      await encryption.commit(pending);
      expect(cloud.files, isEmpty);
      expect(await settings.pendingEnvelope(), isNotNull);
      expect((await vault.read(email)).current?.id, pending.key.id);
      expect(encryption.status.value.pending, isTrue);

      // The next sync writes it first.
      await encryption.flushPending(cloud);
      expect(cloud.files.keys, [pending.envelope.fileName]);
      expect(await settings.pendingEnvelope(), isNull);
      expect(encryption.status.value.pending, isFalse);
      expect(await resolve(), isA<SealedMode>());
    });

    test('a failed flush keeps the envelope pending', () async {
      final pending = await encryption.prepare('a good long passphrase');
      cloud.failNext['write'] = CloudFailureKind.offline;
      await encryption.commit(pending);
      cloud.failNext['write'] = CloudFailureKind.offline;
      await expectLater(
        encryption.flushPending(cloud),
        throwsA(isA<CloudFailure>()),
      );
      expect(await settings.pendingEnvelope(), isNotNull);
      await encryption.flushPending(cloud);
      expect(cloud.files.keys, [pending.envelope.fileName]);
    });

    test('flushPending does nothing when nothing is pending', () async {
      await encryption.flushPending(cloud);
      expect(cloud.calls, isEmpty);
    });

    test('the envelope holds no secret in readable form', () async {
      final pending = await encryption.prepare('a good long passphrase');
      await encryption.commit(pending);
      final text = utf8.decode(
        gzip.decode(cloud.files[pending.envelope.fileName]!),
      );
      expect(text, isNot(contains('a good long passphrase')));
      expect(text, isNot(contains(pending.code.text)));
      expect(text, isNot(contains(encodeBase64Url(pending.key.bytes))));
    });
  });
}
