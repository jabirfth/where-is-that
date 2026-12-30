import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/crypto.dart';
import 'photo_harness.dart';

/// User Story 2: another phone joins with the passphrase or the code.
void main() {
  late PhotoPhone a;
  late PhotoPhone b;

  setUp(() async {
    a = PhotoPhone();
    b = PhotoPhone(cloud: a.cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
  });

  Future<String> named(PhotoPhone phone, String name) async {
    final id = await phone.record();
    await phone.items.rename(id, name);
    return id;
  }

  Future<Set<String?>> names(PhotoPhone phone) async =>
      (await phone.items.watchRecent().first).map((i) => i.name).toSet();

  /// A and B in sync, then A switches encryption on and finishes its
  /// rewrite. Returns the recovery code.
  Future<String> lockedB() async {
    await a.connect();
    await b.connect();
    await named(a, 'Drill');
    await named(b, 'Saw');
    for (var i = 0; i < 2; i++) {
      await a.syncAll();
      await b.syncAll();
    }
    final pending = await a.encryption.prepare('the passphrase of A');
    await a.encryption.commit(pending);
    await a.syncAll();
    await a.syncAll();
    return pending.code.text;
  }

  /// Every write or delete made to the shared cloud so far.
  List<String> changes(PhotoPhone phone) => [
    for (final call in phone.cloud.calls)
      if (call.startsWith('write') || call.startsWith('delete')) call,
  ];

  test('US2-1: a phone without the key writes nothing, skips photos and '
      'keeps its edits', () async {
    await lockedB();
    final before = changes(b).length;
    final photosBefore = Map.of(b.cloud.photos);
    await named(b, 'Ladder');

    await b.syncAll();

    expect(b.engine.status.value.problem, SyncProblem.passphraseNeeded);
    expect(b.encryption.mode, isA<LockedMode>());
    expect(changes(b), hasLength(before), reason: 'nothing written');
    expect(b.cloud.photos.keys, photosBefore.keys);
    expect(await names(b), containsAll(['Saw', 'Ladder']));
  });

  test('US2-4: a locked phone records, moves, renames and searches', () async {
    await lockedB();
    await b.syncAll();
    final id = await named(b, 'Ladder');
    final shed = await b.places.findOrCreate('Shed');
    await b.items.move(id, shed.id);
    await b.items.rename(id, 'Long ladder');
    final found = await b.items.watchSearch('long').first;
    expect(found.single.id, id);
    expect(found.single.placePath, contains('Shed'));
  });

  test('US2-2, SC-008: after the passphrase, both phones see each other, '
      'and B never asks again', () async {
    await lockedB();
    await b.syncAll();
    await named(b, 'Ladder');

    await b.encryption.unlock(Passphrase('the passphrase of A'));
    expect(b.encryption.mode, isA<SealedMode>());
    for (var i = 0; i < 2; i++) {
      await b.syncAll();
      await a.syncAll();
    }
    expect(b.engine.status.value.problem, isNull);
    expect(await names(b), containsAll(['Drill', 'Saw', 'Ladder']));
    expect(await names(a), containsAll(['Drill', 'Saw', 'Ladder']));

    // A restart: the same database and vault, a new Encryption.
    final again = Encryption(
      db: b.db,
      vault: b.vault,
      kdf: const FastKdf(),
      stamps: b.stamps,
      account: b.account,
    );
    addTearDown(again.dispose);
    final mode = await again.resolve(b.cloud, await b.cloud.list());
    expect(mode, isA<SealedMode>());
  });

  test('US2-2: a third phone joins with the recovery code', () async {
    final code = await lockedB();
    final c = PhotoPhone(
      cloud: a.cloud,
      start: DateTime.utc(2026, 12, 21, 12, 9),
    );
    addTearDown(c.close);
    await c.connect();
    await c.syncAll();
    expect(c.engine.status.value.problem, SyncProblem.passphraseNeeded);

    await c.encryption.unlock(RecoveryCode.parse(code.toLowerCase()));
    await c.syncAll();
    expect(c.engine.status.value.problem, isNull);
    expect(await names(c), containsAll(['Drill', 'Saw']));
  });

  test('US2-3, FR-007: a wrong secret changes nothing', () async {
    await lockedB();
    await b.syncAll();
    final before = changes(b).length;
    final writes = b.vault.writes.length;
    final items = await names(b);

    await expectLater(
      b.encryption.unlock(Passphrase('not the passphrase')),
      throwsA(isA<WrongSecret>()),
    );
    await expectLater(
      b.encryption.unlock(RecoveryCode.generate()),
      throwsA(isA<WrongSecret>()),
    );

    expect(b.encryption.mode, isA<LockedMode>());
    expect(changes(b), hasLength(before));
    expect(b.vault.writes, hasLength(writes));
    expect(await names(b), items);
  });
}
