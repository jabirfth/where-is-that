import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';
import 'package:whereisthat/sync/sync_engine.dart';

import '../support/fake_account.dart';
import '../support/fakes.dart';
import '../support/test_database.dart';

void main() {
  late AppDatabase db;
  late StampClock stamps;
  late FakeAccount account;
  late SyncEngine engine;
  late ItemRepository items;
  late LocalSettingsStore settings;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    stamps = StampClock(TickingClock().call);
    account = FakeAccount();
    engine = SyncEngine(db: db, stamps: stamps, account: account);
    addTearDown(engine.dispose);
    items = ItemRepository(db, MemoryPhotoStore(), stamps: stamps);
    settings = LocalSettingsStore(db);
  });

  group('upload', () {
    test('when not connected, nothing reaches the cloud', () async {
      await items.record(const PickedPhoto('/a.jpg'));
      final result = await engine.syncOnce();
      expect(result, SyncResult.notConnected);
      expect(account.cloud.calls, isEmpty);
    });

    test(
      'connecting uploads one compressed file named after the device',
      () async {
        final id = await items.record(const PickedPhoto('/a.jpg'));
        expect(await engine.connect(), 'owner@example.com');
        final device = await settings.deviceId();
        expect(account.cloud.files.keys, ['state-$device.json.gz']);

        // SC-001: every write came through the codec, and is gzip.
        expect(account.cloud.writes, hasLength(1));
        final (name, blob) = account.cloud.writes.single;
        expect(blob.bytes.sublist(0, 2), [0x1f, 0x8b]);
        final snapshot = Snapshot.fromJson(
          Codec.decode(account.cloud.files[name]!),
        );
        expect(snapshot.items.keys, [id]);
        expect(snapshot.device, device);

        expect(await settings.account(), 'owner@example.com');
        expect(await settings.lastSyncAt(), isNotNull);
        expect(engine.current.account, 'owner@example.com');
        expect(engine.current.lastSyncAt, isNotNull);
      },
    );

    test('a sync with no change writes nothing (SC-004)', () async {
      await items.record(const PickedPhoto('/a.jpg'));
      await engine.connect();
      account.cloud.writes.clear();
      expect(await engine.syncOnce(), SyncResult.done);
      expect(account.cloud.writes, isEmpty);

      await items.rename((await items.watchRecent().first).single.id, 'Drill');
      await engine.syncOnce();
      expect(account.cloud.writes, hasLength(1));
    });

    test('a cancelled or refused connection sends nothing', () async {
      await items.record(const PickedPhoto('/a.jpg'));
      account.answer = ConnectAnswer.cancel;
      expect(await engine.connect(), isNull);
      account.answer = ConnectAnswer.refuse;
      expect(await engine.connect(), isNull);
      expect(account.cloud.calls, isEmpty);
      expect(await settings.account(), isNull);
      expect(engine.current.account, isNull);
    });

    test('two syncs at once run as one, then once more', () async {
      await engine.connect();
      account.cloud.calls.clear();
      final first = engine.syncOnce();
      final second = engine.syncOnce();
      await Future.wait([first, second]);
      expect(account.cloud.calls.where((c) => c == 'list'), hasLength(2));
    });
  });
}
