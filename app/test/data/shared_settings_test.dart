import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

/// Settings shared by every phone (specs/005-photo-sync/data-model.md).
void main() {
  late AppDatabase db;
  late StampClock stamps;
  late SharedSettingsStore settings;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    stamps = StampClock(TickingClock().call);
    settings = SharedSettingsStore(db, stamps);
  });

  test('photo backup is off when it was never set', () async {
    expect(await settings.photoBackup(), isFalse);
    expect(await db.select(db.sharedSettings).get(), isEmpty);
  });

  test('switching photo backup stamps the change', () async {
    final before = stamps.next();
    await settings.setPhotoBackup(true);
    expect(await settings.photoBackup(), isTrue);
    final row = await db.select(db.sharedSettings).getSingle();
    expect(row.key, 'photoBackup');
    expect(row.value, 'on');
    expect(row.at, greaterThan(before));

    await settings.setPhotoBackup(false);
    expect(await settings.photoBackup(), isFalse);
    final off = await db.select(db.sharedSettings).getSingle();
    expect(off.value, 'off');
    expect(off.at, greaterThan(row.at));
  });

  test('watching follows every change', () async {
    final seen = <bool>[];
    final subscription = settings.watchPhotoBackup().listen(seen.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();
    await settings.setPhotoBackup(true);
    await pumpEventQueue();
    await settings.setPhotoBackup(false);
    await pumpEventQueue();
    expect(seen, [false, true, false]);
  });
}
