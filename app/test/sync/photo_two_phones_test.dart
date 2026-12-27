import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../support/fake_store.dart';
import 'photo_harness.dart';

/// Two phones on one cloud folder (specs/005-photo-sync).
void main() {
  late FakeStore cloud;
  late PhotoPhone a;
  late PhotoPhone b;

  setUp(() {
    cloud = FakeStore();
    a = PhotoPhone(cloud: cloud);
    b = PhotoPhone(cloud: cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
  });

  test('US1-7: switched on from A, B follows at its next sync', () async {
    await a.record();
    await b.record();
    await a.connect(photoBackup: false);
    await b.connect(photoBackup: false);
    await a.syncAll();
    await b.syncAll();
    expect(cloud.photoWrites, isEmpty);

    await a.shared.setPhotoBackup(true);
    await a.syncAll();
    expect(cloud.photoWrites, hasLength(1));
    await b.syncAll();
    expect(await b.shared.photoBackup(), isTrue);
    expect(cloud.photoWrites, hasLength(2));
  });

  test('US2-1, US2-3, SC-004: one sync on each phone brings the photo over; '
      "B's copy is the compressed one, A's original is unchanged", () async {
    await a.connect();
    await b.connect(photoBackup: false);
    await a.syncAll();
    await b.syncAll();
    final id = await a.record();
    final original = a.photoFiles();

    // A syncs after its quiet time (60 s), B at its next tick (30 s): see
    // sync_scheduler_test.dart for the timing.
    await a.syncAll();
    await b.syncAll();

    final row = await b.row(id);
    expect(row.photoIsCopy, isTrue);
    final copy = b.photos.photo(row.photoFile!).readAsBytesSync();
    expect(copy, cloud.photos[row.photoId]!.bytes);
    expect(copy, isNot(original.values.single));
    expect(a.photoFiles(), original);
    expect((await a.row(id)).photoIsCopy, isFalse);
  });

  group('reinstall (User Story 3)', () {
    test(
      'US3-1 to US3-3: items first, photos next, nothing sent again',
      () async {
        final ids = [for (var i = 0; i < 3; i++) await a.record()];
        await a.connect();
        await a.syncAll();
        expect(cloud.photos, hasLength(3));
        final sent = cloud.photoWrites.length;

        // The reinstalled app is a new phone on the same cloud.
        final c = PhotoPhone(cloud: cloud, start: DateTime.utc(2026, 12, 22));
        addTearDown(c.close);
        await c.connect(photoBackup: false);
        final gate = cloud.holdPhotoReads = Completer<void>();
        await c.engine.syncOnce();
        // US3-1: every item is back before any photo arrived.
        for (final id in ids) {
          final row = await c.row(id);
          expect(row.photoFile, isNull);
        }
        expect(await c.shared.photoBackup(), isTrue);
        // US3-2: items are usable while photos are on their way.
        await c.items.rename(ids.first, 'Ladder');
        expect((await c.row(ids.first)).name, 'Ladder');

        gate.complete();
        await c.sync.run();
        for (final id in ids) {
          expect((await c.row(id)).photoIsCopy, isTrue);
        }
        // US3-3: the reinstalled phone sent no photo.
        await c.syncAll();
        expect(cloud.photoWrites, hasLength(sent));
      },
    );
  });
}
