import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/sync/cloud_store.dart';

import '../support/fake_account.dart';
import 'backup_harness.dart';
import 'export_fixtures.dart';

/// FR-002: export works offline and without any account.
void main() {
  test('an export needs no account and makes no cloud call', () async {
    final phone = BackupPhone();
    addTearDown(phone.close);
    // A cloud that refuses everything, on an account never connected.
    final account = FakeAccount();
    for (final kind in [
      'list',
      'read',
      'write',
      'delete',
      'listPhotos',
      'readPhoto',
      'writePhoto',
      'deletePhoto',
    ]) {
      account.cloud.failNext[kind] = CloudFailureKind.offline;
    }
    await phone.seed(5, withPhotos: 3);

    for (final choice in PhotoChoice.values) {
      final plan = await phone.exporter.plan(choice);
      final (_, data, photos) = await readExport(
        await phone.exporter.run(plan),
      );
      expect(data.liveItems, 5);
      expect(photos, hasLength(3));
    }
    expect(account.cloud.calls, isEmpty);
    expect(await account.store(), isNull);
  });
}
