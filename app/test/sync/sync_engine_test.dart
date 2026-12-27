import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';
import 'package:whereisthat/sync/sync_state.dart';
import 'package:whereisthat/sync/sync_engine.dart';

import '../support/fake_account.dart';
import '../support/fake_store.dart';
import '../support/phone.dart';
import '../support/fakes.dart';
import '../support/test_database.dart';
import 'photo_harness.dart';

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

  group('download and merge (User Story 2)', () {
    late FakeStore cloud;
    late Phone old;
    late Phone fresh;

    setUp(() {
      cloud = FakeStore();
      old = Phone(cloud);
      fresh = Phone(cloud, start: DateTime.utc(2026, 12, 30));
      addTearDown(old.close);
      addTearDown(fresh.close);
    });

    test(
      'a reinstalled phone gets every item, place and deletion back',
      () async {
        final garage = await old.places.findOrCreate('Garage');
        final box = await old.places.findOrCreate('Box 3', parentId: garage.id);
        for (var i = 0; i < 20; i++) {
          final id = await old.items.record(const PickedPhoto('/x.jpg'));
          await old.items.rename(id, 'Thing $i');
          if (i.isEven) await old.items.move(id, box.id);
        }
        final gone = await old.items.record(const PickedPhoto('/y.jpg'));
        await old.items.delete(gone);
        await old.items.finishDelete(gone);
        await old.engine.connect();

        await fresh.engine.connect();
        expect(await fresh.visibleState(), await old.visibleState());
        final restored = await fresh.items.watchRecent().first;
        expect(restored, hasLength(20));
        expect(restored.every((i) => i.photoFile == null), isTrue);
        expect(restored.where((i) => i.placeId == box.id).first.placePath, [
          'Garage',
          'Box 3',
        ]);
      },
    );

    test('items recorded before connecting are kept and uploaded', () async {
      await old.items.record(const PickedPhoto('/x.jpg'));
      await old.engine.connect();
      final early = await fresh.items.record(const PickedPhoto('/z.jpg'));
      await fresh.engine.connect();
      expect(await fresh.items.watchRecent().first, hasLength(2));
      await old.engine.syncOnce();
      final onOld = await old.items.watchRecent().first;
      expect(onOld.map((i) => i.id), contains(early));
      expect(await fresh.visibleState(), await old.visibleState());
    });

    test('files already merged are not downloaded again', () async {
      await old.items.record(const PickedPhoto('/x.jpg'));
      await old.engine.connect();
      await fresh.engine.connect();
      cloud.calls.clear();
      await fresh.engine.syncOnce();
      expect(cloud.calls.where((c) => c.startsWith('read:')), isEmpty);
    });

    test('1,000 items restore within 30 s (SC-002)', () async {
      await old.db.batch((batch) {
        batch.insertAll(old.db.items, [
          for (var i = 0; i < 1000; i++)
            ItemsCompanion.insert(
              id: 'item$i',
              name: Value('Thing number $i'),
              nameKey: Value('thing number $i'),
              photoId: Value('p$i'),
              createdAt: i,
              updatedAt: i,
              nameAt: i,
              placeAt: i,
              deletedChangedAt: i,
            ),
        ]);
      });
      await old.engine.connect();
      final watch = Stopwatch()..start();
      await fresh.engine.connect();
      watch.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
      expect(await fresh.db.select(fresh.db.items).get(), hasLength(1000));
    });
  });

  group('disconnect and reconnect (User Story 4)', () {
    test('after disconnect nothing reaches the cloud, and the cloud file '
        'stays', () async {
      await items.record(const PickedPhoto('/a.jpg'));
      await engine.connect();
      final files = {...account.cloud.files};
      await engine.disconnect();
      expect(account.signOutCalls, 1);
      account.cloud.calls.clear();

      await items.record(const PickedPhoto('/b.jpg'));
      expect(await engine.syncOnce(), SyncResult.notConnected);
      expect(account.cloud.calls, isEmpty);
      expect(account.cloud.files, files);
      expect(engine.current.connected, isFalse);
    });

    test(
      'reconnecting the same account sends what changed meanwhile',
      () async {
        await items.record(const PickedPhoto('/a.jpg'));
        await engine.connect();
        await engine.disconnect();
        final later = await items.record(const PickedPhoto('/b.jpg'));
        await engine.connect();
        final (name, _) = account.cloud.writes.last;
        final snapshot = Snapshot.fromJson(
          Codec.decode(account.cloud.files[name]!),
        );
        expect(snapshot.items.keys, contains(later));
      },
    );

    test('another account starts from its own folder', () async {
      final other = Phone(FakeStore());
      addTearDown(other.close);
      await other.items.record(const PickedPhoto('/o.jpg'));
      await other.engine.connect();

      await items.record(const PickedPhoto('/a.jpg'));
      await engine.connect();
      await engine.disconnect();
      expect(await settings.uploadedHash(), isNotNull);

      // The second account's folder already holds the other phone's file.
      account.cloud.files
        ..clear()
        ..addAll(other.account.cloud.files);
      account.email = 'second@example.com';
      await engine.connect();
      expect(await settings.account(), 'second@example.com');
      expect(await items.watchRecent().first, hasLength(2));
      final device = await settings.deviceId();
      expect(account.cloud.files.keys, contains('state-$device.json.gz'));
    });
  });

  group('large collections', () {
    test(
      'a sync of 5,000 items never blocks the screen for more than 100 ms',
      () async {
        // A file database on its own isolate, as on the phone.
        final dir = await Directory.systemTemp.createTemp('wit_sync_');
        addTearDown(() => dir.delete(recursive: true));
        final big = AppDatabase(
          DatabaseConnection(
            NativeDatabase.createInBackground(File('${dir.path}/db.sqlite')),
            closeStreamsSynchronously: true,
          ),
        );
        addTearDown(big.close);
        final bigStamps = StampClock(TickingClock().call);
        final bigEngine = SyncEngine(
          db: big,
          stamps: bigStamps,
          account: account,
        );
        addTearDown(bigEngine.dispose);
        expect(await bigEngine.connect(), 'owner@example.com');

        // Another phone wrote 5,000 items to the cloud.
        final other = testDatabase();
        addTearDown(other.close);
        await other.batch((b) {
          b.insertAll(other.items, [
            for (var i = 0; i < 5000; i++)
              ItemsCompanion.insert(
                id: 'item-$i',
                name: Value('Thing number $i'),
                nameKey: Value('thing number $i'),
                photoFile: Value('photo-$i.jpg'),
                photoId: Value('photo-$i'),
                createdAt: 1000 + i,
                updatedAt: 1000 + i,
                nameAt: 1000 + i,
                placeAt: 1000 + i,
                deletedChangedAt: 1000 + i,
              ),
          ]);
        });
        final remote = await SyncState(
          other,
          StampClock(TickingClock().call),
        ).export('other-phone');
        account.cloud.files['state-other-phone.json.gz'] = Codec.encode(
          remote.toJson(),
        ).bytes;

        // Measure the longest gap between ticks of the screen's isolate.
        var longest = Duration.zero;
        final watch = Stopwatch()..start();
        var last = watch.elapsed;
        final ticker = Timer.periodic(const Duration(milliseconds: 5), (_) {
          final now = watch.elapsed;
          if (now - last > longest) longest = now - last;
          last = now;
        });
        final result = await bigEngine.syncOnce();
        ticker.cancel();

        expect(result, SyncResult.done);
        final count = await big.items.count().getSingle();
        expect(count, 5000);
        // ignore: avoid_print
        print(
          'sync took ${watch.elapsedMilliseconds} ms, '
          'longest pause ${longest.inMilliseconds} ms',
        );
        expect(longest, lessThan(const Duration(milliseconds: 100)));
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('photos', () {
    late PhotoPhone phone;
    late SyncEngine withPhotos;

    setUp(() {
      phone = PhotoPhone();
      addTearDown(phone.close);
      withPhotos = SyncEngine(
        db: phone.db,
        stamps: phone.stamps,
        account: phone.account,
        photos: phone.sync,
      );
      addTearDown(withPhotos.dispose);
    });

    test('a sync starts sending photos', () async {
      await phone.record();
      await phone.connect();
      expect(await withPhotos.syncOnce(), SyncResult.done);
      await phone.sync.run(); // Waits for the pass the sync started.
      expect(phone.cloud.photoWrites, hasLength(1));
    });

    test(
      'FR-007, SC-006: a sync does not wait for a slow photo upload',
      () async {
        await phone.record();
        await phone.connect();
        final gate = phone.cloud.holdPhotoWrites = Completer<void>();
        expect(await withPhotos.syncOnce(), SyncResult.done);
        expect(phone.cloud.files, hasLength(1));
        await uploading(phone);

        // An edit during the upload still reaches the cloud at once.
        final before = phone.cloud.writes.length;
        await phone.items.rename(await phone.record(), 'Drill');
        expect(await withPhotos.syncOnce(), SyncResult.done);
        expect(phone.cloud.writes.length, before + 1);
        gate.complete();
        await phone.sync.run();
      },
    );

    test('FR-019: disconnecting stops photo work', () async {
      for (var i = 0; i < 3; i++) {
        await phone.record();
      }
      await phone.connect();
      final gate = phone.cloud.holdPhotoWrites = Completer<void>();
      await withPhotos.syncOnce();
      await uploading(phone);
      final disconnecting = withPhotos.disconnect();
      gate.complete();
      await disconnecting;
      await phone.sync.run();
      expect(phone.cloud.photoWrites, hasLength(1));
    });
  });

  test(
    'FR-020: an increment 3 phone ignores the photo files it lists',
    () async {
      final cloud = FakeStore()..unfilteredListing = true;
      final a = Phone(cloud);
      final b = Phone(cloud);
      addTearDown(a.close);
      addTearDown(b.close);
      final id = await a.items.record(const PickedPhoto('/a.jpg'));
      await a.engine.connect();
      final bytes = Codec.encode({'not': 'a photo'}).bytes;
      cloud.photos['p1'] = StoredPhoto(bytes, null, cloud.now);
      expect((await cloud.list()).map((f) => f.name), contains('photo-p1.jpg'));

      await b.engine.connect();
      expect(b.engine.current.problem, isNull);
      expect(await b.items.watchItem(id).first, isNotNull);
      expect(cloud.calls, isNot(contains('read:photo-p1.jpg')));
    },
  );
}
