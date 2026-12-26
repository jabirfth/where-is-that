import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/local_settings.dart';

import '../support/test_database.dart';

void main() {
  late AppDatabase db;
  late LocalSettingsStore settings;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    settings = LocalSettingsStore(db);
  });

  test('the device id is created once and kept', () async {
    final first = await settings.deviceId();
    expect(first, hasLength(36));
    expect(await settings.deviceId(), first);
    expect(await LocalSettingsStore(db).deviceId(), first);
  });

  test('every key reads back what was written, and absent is null', () async {
    expect(await settings.account(), isNull);
    expect(await settings.lastSyncAt(), isNull);
    expect(await settings.problem(), isNull);
    expect(await settings.offerDismissed(), isFalse);
    expect(await settings.uploadedHash(), isNull);
    expect(await settings.seen('state-a.json.gz'), isNull);

    await settings.setAccount('owner@example.com');
    await settings.setLastSyncAt(1234);
    await settings.setProblem(SyncProblem.driveFull);
    await settings.setOfferDismissed();
    await settings.setUploadedHash('abc');
    await settings.setSeen('state-a.json.gz', 'md5-1');

    expect(await settings.account(), 'owner@example.com');
    expect(await settings.lastSyncAt(), 1234);
    expect(await settings.problem(), SyncProblem.driveFull);
    expect(await settings.offerDismissed(), isTrue);
    expect(await settings.uploadedHash(), 'abc');
    expect(await settings.seen('state-a.json.gz'), 'md5-1');

    await settings.setProblem(null);
    expect(await settings.problem(), isNull);
  });

  test('every problem code survives a round trip', () async {
    for (final problem in SyncProblem.values) {
      await settings.setProblem(problem);
      expect(await settings.problem(), problem);
    }
  });

  test('an unknown stored problem code reads as unknown', () async {
    await db
        .into(db.localSettings)
        .insert(const LocalSetting(key: 'problem', value: 'fromTheFuture'));
    expect(await settings.problem(), SyncProblem.unknown);
  });

  test('another account clears the upload hash and the seen files', () async {
    await settings.setAccount('a@example.com');
    await settings.setUploadedHash('abc');
    await settings.setSeen('state-a.json.gz', 'md5-1');
    await settings.setSeen('state-b.json.gz', 'md5-2');

    await settings.setAccount('a@example.com');
    expect(await settings.uploadedHash(), 'abc');

    await settings.setAccount('b@example.com');
    expect(await settings.uploadedHash(), isNull);
    expect(await settings.seen('state-a.json.gz'), isNull);
    expect(await settings.seen('state-b.json.gz'), isNull);
    expect(await settings.account(), 'b@example.com');
  });

  test('disconnecting keeps what lets the same account resume', () async {
    await settings.setAccount('a@example.com');
    await settings.setSeen('state-b.json.gz', 'md5-2');
    await settings.setAccount(null);
    expect(await settings.account(), isNull);
    expect(await settings.seen('state-b.json.gz'), 'md5-2');
    await settings.setAccount('a@example.com');
    expect(await settings.seen('state-b.json.gz'), 'md5-2');
  });

  group('photo backup keys', () {
    test('Wi-Fi only is on until switched off', () async {
      expect(await settings.photoWifiOnly(), isTrue);
      await settings.setPhotoWifiOnly(false);
      expect(await settings.photoWifiOnly(), isFalse);
      await settings.setPhotoWifiOnly(true);
      expect(await settings.photoWifiOnly(), isTrue);
    });

    test('the photo problem and the cloud space read back', () async {
      expect(await settings.photoProblem(), isNull);
      expect(await settings.photoCloudBytes(), isNull);
      await settings.setPhotoProblem(PhotoProblem.driveFull);
      await settings.setPhotoCloudBytes(123456);
      expect(await settings.photoProblem(), PhotoProblem.driveFull);
      expect(await settings.photoCloudBytes(), 123456);
      await settings.setPhotoProblem(null);
      expect(await settings.photoProblem(), isNull);
    });
  });
}
