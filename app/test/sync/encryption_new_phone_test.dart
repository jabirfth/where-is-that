import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/encryption.dart';

import 'photo_harness.dart';

/// User Story 3: everything comes back on a new phone or after a
/// reinstall.
void main() {
  late PhotoPhone a;

  setUp(() async {
    a = PhotoPhone();
    addTearDown(a.close);
  });

  /// [count] items with photos, in five places, on an encrypted account
  /// whose rewrite is finished. Returns the recovery code.
  Future<String> encryptedAccount(int count) async {
    for (var i = 0; i < count; i++) {
      final id = await a.record();
      await a.items.rename(id, 'Item $i');
      final place = await a.places.findOrCreate('Shelf ${i % 5}');
      await a.items.move(id, place.id);
    }
    await a.connect();
    await a.syncAll();
    final pending = await a.encryption.prepare('the passphrase of A');
    await a.encryption.commit(pending);
    for (var i = 0; i < 5; i++) {
      await a.syncAll();
      if (a.encryption.status.value.rewriteLeft == 0) break;
    }
    expect(a.encryption.status.value.rewriteLeft, 0);
    expect(a.cloud.photos.values.every((p) => p.keyId != null), isTrue);
    return pending.code.text;
  }

  PhotoPhone newPhone() {
    final phone = PhotoPhone(
      cloud: a.cloud,
      start: DateTime.utc(2026, 12, 21, 12, 9),
    );
    addTearDown(phone.close);
    return phone;
  }

  test(
    'US3-1: a reinstalled phone is locked before restoring anything',
    () async {
      await encryptedAccount(2);
      final c = newPhone();
      await c.connect();
      await c.encryption.start();
      await c.syncAll();
      expect(c.encryption.mode, isA<LockedMode>());
      expect(c.engine.status.value.problem, SyncProblem.passphraseNeeded);
      expect(c.encryption.status.value.restored, isFalse);
      expect(await c.items.watchRecent().first, isEmpty);
    },
  );

  test('US3-2, SC-002: with the recovery code, 50 items and their places '
      'come back, then their photos', () async {
    final code = await encryptedAccount(50);
    final c = newPhone();
    await c.connect();
    await c.syncAll();

    await c.encryption.unlock(RecoveryCode.parse(code));
    c.cloud.calls.clear();
    for (var i = 0; i < 3; i++) {
      await c.syncAll();
    }

    final items = await c.items.watchRecent().first;
    expect(items, hasLength(50));
    expect(
      items.map((i) => '${i.placePath}').toSet(),
      hasLength(5),
      reason: 'places restored',
    );
    for (final item in items) {
      expect((await c.row(item.id)).photoFile, isNotNull);
    }
    final calls = c.cloud.calls;
    final lastState = calls.lastIndexWhere((n) => n.startsWith('read:state-'));
    final firstPhoto = calls.indexWhere((n) => n.startsWith('readPhoto:'));
    expect(lastState, lessThan(firstPhoto), reason: 'items before photos');
    expect(c.encryption.status.value.restored, isTrue);
  });

  test(
    'US3-4: left unanswered, the phone works and the cloud is untouched',
    () async {
      await encryptedAccount(2);
      final before = Map.of(a.cloud.files);
      final photos = Map.of(a.cloud.photos);
      final c = newPhone();
      await c.connect();
      final id = await c.record();
      await c.items.rename(id, 'Kept here');
      for (var i = 0; i < 3; i++) {
        await c.syncAll();
      }
      expect(a.cloud.files, before);
      expect(a.cloud.photos, photos);
      expect((await c.items.watchRecent().first).single.name, 'Kept here');
    },
  );

  test(
    'disconnecting forgets the key; another account never uses it',
    () async {
      await encryptedAccount(1);
      expect(a.vault.rings[a.account.email]?.current, isNotNull);

      await a.engine.disconnect();
      expect(a.vault.rings[a.account.email]?.current, isNull);
      expect(a.encryption.mode, isNull);

      a.account.email = 'other@example.com';
      await a.connect();
      await a.syncAll();
      expect(a.encryption.mode, isA<LockedMode>());
      expect(a.encryption.ring.keys, isEmpty);
    },
  );
}
