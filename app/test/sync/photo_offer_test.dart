import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/local_settings.dart';

import '../support/fake_store.dart';
import 'photo_harness.dart';

/// The one-time offer to download the photos in the cloud while photo
/// backup is off (specs/005-photo-sync, FR-022, User Story 3 scenarios 4
/// to 6).
void main() {
  late FakeStore cloud;
  late PhotoPhone a;
  late PhotoPhone c;
  late List<String> ids;

  /// Phone A backs up 3 photos, then switches photo backup off; C is the
  /// reinstalled app on the same cloud, connected with nothing local yet.
  setUp(() async {
    cloud = FakeStore();
    a = PhotoPhone(cloud: cloud);
    addTearDown(a.close);
    ids = [for (var i = 0; i < 3; i++) await a.record()];
    await a.connect();
    await a.syncAll();
    await a.shared.setPhotoBackup(false);
    await a.syncAll();
    expect(cloud.photos, hasLength(3));

    c = PhotoPhone(cloud: cloud, start: DateTime.utc(2026, 12, 28));
    addTearDown(c.close);
    await c.connect(photoBackup: false);
  });

  List<String> photoCalls() => [
    for (final call in cloud.calls)
      if (call.contains('Photo')) call,
  ];

  test('US3-4: after a reinstall with backup off, the offer states how many '
      'photos and their size, and backup stays off', () async {
    await c.syncAll();
    expect(await c.shared.photoBackup(), isFalse);
    final offer = c.sync.status.value.offer;
    expect(offer, isNotNull);
    expect(offer!.count, 3);
    expect(
      offer.bytes,
      cloud.photos.values.fold<int>(0, (sum, p) => sum + p.bytes.length),
    );
    for (final id in ids) {
      expect((await c.row(id)).photoFile, isNull);
    }
    expect(cloud.calls.where((call) => call.startsWith('readPhoto:')), isEmpty);
  });

  test('US3-5: accepting fetches every photo, sends none, removes none, and '
      'leaves backup off on every phone', () async {
    await c.syncAll();
    final writes = cloud.photoWrites.length;
    await c.sync.acceptOffer();
    await c.sync.idle;
    for (final id in ids) {
      final row = await c.row(id);
      expect(row.photoFile, isNotNull);
      expect(row.photoIsCopy, isTrue);
    }
    expect(c.sync.status.value.offer, isNull);
    expect(cloud.photoWrites, hasLength(writes));
    expect(
      cloud.calls.where((call) => call.startsWith('deletePhoto:')),
      isEmpty,
    );
    expect(cloud.photos, hasLength(3));
    await c.syncAll();
    await a.syncAll();
    expect(await c.shared.photoBackup(), isFalse);
    expect(await a.shared.photoBackup(), isFalse);
  });

  test(
    'US3-5: a photo of this phone is never sent while downloading',
    () async {
      final mine = await c.record();
      await c.syncAll();
      await c.sync.acceptOffer();
      await c.sync.idle;
      final photoId = (await c.row(mine)).photoId;
      expect(cloud.photoWrites.map((w) => w.$1), isNot(contains(photoId)));
    },
  );

  test('US3-5: on a metered network with Wi-Fi only, the download waits for '
      'Wi-Fi', () async {
    await c.syncAll();
    c.device.unmetered = false;
    await c.sync.acceptOffer();
    await c.sync.idle;
    expect(cloud.calls.where((call) => call.startsWith('readPhoto:')), isEmpty);
    expect(c.sync.status.value.waitingForWifi, isTrue);
    expect(c.sync.status.value.toFetch, 3);

    c.device.unmetered = true;
    await c.syncAll();
    for (final id in ids) {
      expect((await c.row(id)).photoFile, isNotNull);
    }
  });

  test(
    'US3-5: the download stops before the phone runs out of space',
    () async {
      await c.syncAll();
      c.device.free = 100 * 1024 * 1024;
      await c.sync.acceptOffer();
      await c.sync.idle;
      expect(
        cloud.calls.where((call) => call.startsWith('readPhoto:')),
        isEmpty,
      );
      expect(c.sync.status.value.problem, PhotoProblem.phoneFull);
    },
  );

  test('once every photo arrived, the answer is done and no photo call '
      'follows', () async {
    await c.syncAll();
    await c.sync.acceptOffer();
    await c.sync.idle;
    await c.syncAll();
    expect(await c.settings.photoOffer(), PhotoOfferAnswer.done);
    final before = photoCalls().length;
    for (var i = 0; i < 3; i++) {
      await c.syncAll();
    }
    expect(photoCalls(), hasLength(before));
    expect(c.sync.status.value.offer, isNull);
  });

  test('an interrupted download goes on at the next pass', () async {
    await c.syncAll();
    c.device.unmetered = false;
    await c.sync.acceptOffer();
    await c.sync.idle;
    expect(await c.settings.photoOffer(), PhotoOfferAnswer.accepted);
    expect(c.sync.status.value.offer, isNull);
  });

  test('US3-6: declining stores the answer; nothing is fetched and the offer '
      'never comes back', () async {
    await c.syncAll();
    await c.sync.declineOffer();
    expect(c.sync.status.value.offer, isNull);
    expect(await c.settings.photoOffer(), PhotoOfferAnswer.declined);
    final before = photoCalls().length;
    for (var i = 0; i < 3; i++) {
      await c.syncAll();
    }
    expect(photoCalls(), hasLength(before));
    expect(c.sync.status.value.offer, isNull);
    for (final id in ids) {
      expect((await c.row(id)).photoFile, isNull);
    }
  });

  test(
    'US3-6: after declining, switching backup on fetches the photos',
    () async {
      await c.syncAll();
      await c.sync.declineOffer();
      await c.shared.setPhotoBackup(true);
      await c.syncAll();
      for (final id in ids) {
        expect((await c.row(id)).photoFile, isNotNull);
      }
    },
  );

  test('no offer when the cloud holds none of the missing photos', () async {
    cloud.photos.clear();
    await c.syncAll();
    expect(c.sync.status.value.offer, isNull);
  });

  test('SC-001: a phone holding all its photos makes no photo call while '
      'backup is off', () async {
    final before = photoCalls().length;
    for (var i = 0; i < 3; i++) {
      await a.syncAll();
    }
    expect(photoCalls(), hasLength(before));
    expect(a.sync.status.value.offer, isNull);
  });

  test('not connected: no offer and no photo call', () async {
    await c.syncAll();
    await c.engine.disconnect();
    final before = photoCalls().length;
    await c.sync.run();
    expect(photoCalls(), hasLength(before));
    expect(c.sync.status.value.offer, isNull);
  });
}
