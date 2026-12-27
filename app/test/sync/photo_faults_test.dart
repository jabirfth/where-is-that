import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/cloud_store.dart';

import '../support/fake_store.dart';
import 'photo_harness.dart';

/// User Story 6 of specs/005-photo-sync: faults never change local data,
/// and the backup completes once they are gone (SC-007).
void main() {
  late FakeStore cloud;
  late PhotoPhone a;

  setUp(() async {
    cloud = FakeStore();
    a = PhotoPhone(cloud: cloud);
    addTearDown(a.close);
    for (var i = 0; i < 3; i++) {
      await a.record();
    }
    await a.connect();
  });

  /// Everything local that a fault must leave alone.
  Future<String> local(PhotoPhone phone) async {
    final rows = (await phone.db.select(phone.db.items).get()).toString();
    final files = phone.photoFiles().map(
      (k, v) => MapEntry(k, Object.hashAll(v)),
    );
    return '$rows $files';
  }

  test(
    'US6-1: an interrupted upload stores nothing and is sent again',
    () async {
      final before = await local(a);
      cloud.cutNextPhotoWrite = true;
      await a.syncAll();
      expect(cloud.photos, isEmpty);
      expect(a.sync.status.value.problem, PhotoProblem.offline);
      expect(await local(a), before);

      await a.syncAll();
      expect(cloud.photos, hasLength(3));
      expect(a.sync.status.value.problem, isNull);
    },
  );

  test('US6-2: a full Drive stops photos, not the item backup', () async {
    final before = await local(a);
    cloud.photoSpaceLeft = 0;
    await a.syncAll();
    expect(cloud.files, hasLength(1)); // The state file was written.
    expect(cloud.photos, isEmpty);
    expect(a.sync.status.value.problem, PhotoProblem.driveFull);
    expect(await a.settings.photoProblem(), PhotoProblem.driveFull);
    expect(await local(a), before);

    cloud.photoSpaceLeft = null;
    await a.syncAll();
    expect(cloud.photos, hasLength(3));
    expect(a.sync.status.value.problem, isNull);
  });

  test('US6-3: a damaged copy is removed by B and sent again by A', () async {
    final b = PhotoPhone(cloud: cloud, start: DateTime.utc(2026, 12, 21, 13));
    addTearDown(b.close);
    await b.connect(photoBackup: false);
    await a.syncAll();
    final victim = cloud.photos.keys.first;
    cloud.corruptPhoto(victim);

    await b.syncAll();
    expect(cloud.photos, isNot(contains(victim)));
    expect(b.photoFiles(), hasLength(2));
    final beforeB = await local(b);

    await a.syncAll();
    expect(cloud.photos, contains(victim));
    await b.syncAll();
    expect(b.photoFiles(), hasLength(3));
    expect(beforeB, isNot(await local(b))); // Only the new copy was added.
  });

  test('an expired sign-in, then no network: nothing local changes', () async {
    final before = await local(a);
    a.account.expired = true;
    await a.sync.run();
    expect(a.sync.status.value.problem, PhotoProblem.signInNeeded);
    expect(cloud.photos, isEmpty);

    a.account.expired = false;
    cloud.failNext['listPhotos'] = CloudFailureKind.offline;
    await a.sync.run();
    expect(a.sync.status.value.problem, PhotoProblem.offline);
    expect(await local(a), before);

    await a.sync.run();
    expect(cloud.photos, hasLength(3));
  });

  test(
    'US6-5: with photo uploads failing, an edit still reaches the cloud',
    () async {
      cloud.photoSpaceLeft = 0;
      await a.syncAll();
      final writes = cloud.writes.length;
      final id = await a.record();
      await a.items.rename(id, 'Drill');
      await a.engine.syncOnce();
      expect(cloud.writes.length, writes + 1);
      await a.sync.run();
      expect(cloud.photos, isEmpty);
    },
  );

  test('photos that cannot be compressed are skipped and kept', () async {
    a.compressor.fail = true;
    final before = await local(a);
    await a.sync.run();
    expect(cloud.photos, isEmpty);
    expect(await local(a), before);
  });
}
