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
}
