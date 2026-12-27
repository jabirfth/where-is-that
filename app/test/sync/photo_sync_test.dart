import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/sync/photo_sync.dart';

import '../support/fake_store.dart';
import '../support/jpeg.dart';
import 'photo_harness.dart';

/// specs/005-photo-sync: sending, fetching and cleaning up photos.
void main() {
  late PhotoPhone a;

  setUp(() {
    a = PhotoPhone();
    addTearDown(a.close);
  });

  group('sending (User Story 1)', () {
    test(
      'US1-1, SC-001: with photo backup off, no photo is ever sent',
      () async {
        await a.record();
        await a.record();
        await a.connect(photoBackup: false);
        for (var i = 0; i < 10; i++) {
          await a.sync.run();
        }
        expect(a.cloud.photoWrites, isEmpty);
        expect(a.cloud.calls.where((c) => c.contains('Photo')), isEmpty);
        expect(a.compressor.compressed, isEmpty);
        expect(a.sync.status.value.on, isFalse);
      },
    );

    test(
      'US1-3: every original is sent once, through the compressor',
      () async {
        final ids = [await a.record(), await a.record(), await a.record()];
        await a.connect();
        await a.sync.run();
        final photoIds = [for (final id in ids) (await a.row(id)).photoId];
        expect(a.cloud.photoWrites.map((w) => w.$1), unorderedEquals(photoIds));
        expect(a.compressor.compressed, hasLength(3));
        expect(a.sync.status.value.toSend, 0);
        expect(a.sync.status.value.problem, isNull);
      },
    );

    test('SC-003: the originals are byte-for-byte unchanged', () async {
      await a.record();
      await a.record();
      final before = a.photoFiles();
      await a.connect();
      await a.sync.run();
      expect(a.cloud.photoWrites, hasLength(2));
      expect(a.photoFiles(), before);
    });

    test('FR-006: a photo already in the cloud is not sent again', () async {
      await a.record();
      await a.connect();
      await a.sync.run();
      await a.sync.run();
      expect(a.cloud.photoWrites, hasLength(1));
    });

    test('FR-006: a fetched copy is never sent', () async {
      final id = await a.record();
      await (a.db.update(a.db.items)..where((t) => t.id.equals(id))).write(
        const ItemsCompanion(photoIsCopy: Value(true)),
      );
      await a.connect();
      await a.sync.run();
      expect(a.cloud.photoWrites, isEmpty);
    });

    test(
      'US1-4: on a metered network with Wi-Fi only, nothing is sent',
      () async {
        await a.record();
        await a.connect();
        a.device.unmetered = false;
        await a.sync.run();
        expect(a.cloud.photoWrites, isEmpty);
        expect(a.sync.status.value.waitingForWifi, isTrue);
        expect(a.sync.status.value.toSend, 1);
        expect(await a.settings.photoProblem(), PhotoProblem.waitingForWifi);

        // US4-2: without Wi-Fi only, it goes on mobile data.
        await a.settings.setPhotoWifiOnly(false);
        await a.sync.run();
        expect(a.cloud.photoWrites, hasLength(1));
        expect(a.sync.status.value.waitingForWifi, isFalse);
      },
    );

    test('US1-6: a new item is sent at the next run', () async {
      await a.record();
      await a.connect();
      await a.sync.run();
      final id = await a.record();
      await a.sync.run();
      expect(a.cloud.photoWrites.last.$1, (await a.row(id)).photoId);
    });

    test('switching photo backup off clears its problem', () async {
      await a.record();
      await a.connect();
      a.cloud.photoSpaceLeft = 0;
      await a.sync.run();
      expect(await a.settings.photoProblem(), PhotoProblem.driveFull);
      await a.shared.setPhotoBackup(false);
      await a.sync.run();
      expect(await a.settings.photoProblem(), isNull);
      expect(a.sync.status.value.problem, isNull);
    });

    test('nothing is sent when not connected', () async {
      await a.record();
      await a.shared.setPhotoBackup(true);
      await a.sync.run();
      expect(a.cloud.calls, isEmpty);
    });

    test('stop() ends the run after the photo in progress', () async {
      for (var i = 0; i < 3; i++) {
        await a.record();
      }
      await a.connect();
      final gate = a.cloud.holdPhotoWrites = Completer<void>();
      final run = a.sync.run();
      await uploading(a);
      a.sync.stop();
      gate.complete();
      await run;
      expect(a.cloud.photoWrites, hasLength(1));
    });

    test('estimateBytes compresses at most 3 photos and scales up', () async {
      for (var i = 0; i < 5; i++) {
        await a.record();
      }
      await a.connect(photoBackup: false);
      final estimate = await a.sync.estimateBytes();
      expect(a.compressor.compressed, hasLength(3));
      // FakeCompressor gives about 100-byte photos.
      expect(estimate, inInclusiveRange(5 * 50, 5 * 200));
      expect(a.cloud.photoWrites, isEmpty);
    });
  });

  group('fetching (User Story 2)', () {
    /// An item recorded on another phone, whose photo is in the cloud
    /// unless [inCloud] is false.
    Future<String> remoteItem(
      String photoId, {
      int createdAt = 1000,
      bool inCloud = true,
      bool deleted = false,
    }) async {
      await a.db
          .into(a.db.items)
          .insert(
            ItemsCompanion.insert(
              id: 'item-$photoId',
              photoId: Value(photoId),
              createdAt: createdAt,
              updatedAt: createdAt,
              nameAt: createdAt,
              placeAt: createdAt,
              deletedChangedAt: createdAt,
              deletedAt: Value(deleted ? createdAt : null),
            ),
          );
      if (inCloud) {
        final bytes = fakeJpeg(1600, 1200, seed: photoId.hashCode);
        a.cloud.photos[photoId] = StoredPhoto(
          bytes,
          sha256.convert(bytes).toString(),
          a.cloud.now,
        );
      }
      return 'item-$photoId';
    }

    test(
      'US2-1: missing photos are fetched, newest first, as copies',
      () async {
        final old = await remoteItem('old', createdAt: 1000);
        final recent = await remoteItem('recent', createdAt: 2000);
        await a.connect();
        final before = await a.row(old);
        await a.sync.run();
        final reads = a.cloud.calls.where((c) => c.startsWith('readPhoto:'));
        expect(reads, ['readPhoto:recent', 'readPhoto:old']);
        for (final id in [old, recent]) {
          final row = await a.row(id);
          expect(row.photoFile, '${row.photoId}.jpg');
          expect(row.photoIsCopy, isTrue);
          expect(
            a.photos.photo(row.photoFile!).readAsBytesSync(),
            a.cloud.photos[row.photoId]!.bytes,
          );
          expect(a.photos.thumbnail(row.photoFile!).existsSync(), isTrue);
        }
        // No synced detail changed: no stamp moved.
        final after = await a.row(old);
        expect(after.updatedAt, before.updatedAt);
        expect(after.nameAt, before.nameAt);
        expect(a.sync.status.value.toFetch, 0);
        // FR-006: copies are not sent back.
        expect(a.cloud.photoWrites, isEmpty);
      },
    );

    test('US2-2: a photo not yet in the cloud keeps the placeholder', () async {
      final id = await remoteItem('later', inCloud: false);
      await a.connect();
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
    });

    test('a deleted item is not fetched', () async {
      final id = await remoteItem('gone', deleted: true);
      await a.connect();
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      expect(a.cloud.calls, isNot(contains('readPhoto:gone')));
    });

    test('US2-4: fetched photos stay when the cloud is out of reach', () async {
      final id = await remoteItem('kept');
      await a.connect();
      await a.sync.run();
      a.account.signedIn = false;
      await a.sync.run();
      expect((await a.row(id)).photoFile, 'kept.jpg');
      expect(a.photos.photo('kept.jpg').existsSync(), isTrue);
    });

    test('FR-012: Wi-Fi only blocks fetching on a metered network', () async {
      final id = await remoteItem('wait');
      await a.connect();
      a.device.unmetered = false;
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      expect(a.sync.status.value.waitingForWifi, isTrue);
    });

    test('FR-018: fetching stops before the phone runs out of space', () async {
      final id = await remoteItem('big');
      await a.connect();
      a.device.free = PhotoSync.spaceMargin + 10;
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      expect(a.sync.status.value.problem, PhotoProblem.phoneFull);
      expect(a.cloud.calls, isNot(contains('readPhoto:big')));
    });

    test('FR-011: a damaged cloud copy is discarded and deleted', () async {
      final id = await remoteItem('bad');
      a.cloud.corruptPhoto('bad');
      await a.connect();
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      expect(a.photoFiles(), isEmpty);
      expect(a.cloud.photos, isNot(contains('bad')));
      expect(a.sync.status.value.problem, PhotoProblem.damagedPhoto);
    });

    test('a failed download is retried; the cloud copy stays', () async {
      final id = await remoteItem('flaky');
      a.cloud.damagedPhotoReads.add('flaky');
      await a.connect();
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      expect(a.cloud.photos, contains('flaky'));
      a.cloud.damagedPhotoReads.clear();
      await a.sync.run();
      expect((await a.row(id)).photoFile, 'flaky.jpg');
    });

    test('FR-003: with photo backup off, nothing is fetched', () async {
      final id = await remoteItem('off');
      await a.connect(photoBackup: false);
      await a.sync.run();
      expect((await a.row(id)).photoFile, isNull);
      // Only a listing, for the download offer (FR-022); once it is
      // answered no, no call at all.
      expect(a.cloud.calls, ['listPhotos']);
      await a.sync.declineOffer();
      await a.sync.run();
      expect(a.cloud.calls, ['listPhotos']);
    });
  });

  group('clean-up (User Story 5)', () {
    final t0 = DateTime.utc(2026, 12, 26, 12);

    Future<String> sentItem(PhotoPhone phone) async {
      final id = await phone.record();
      await phone.connect();
      phone.cloud.now = t0;
      await phone.sync.run();
      expect(phone.cloud.photos, hasLength(1));
      return id;
    }

    test('US5-1: the photo of an item deleted over 24 h ago goes', () async {
      final id = await sentItem(a);
      await a.items.delete(id);
      await a.items.finishDelete(id);
      a.cloud.now = t0.add(const Duration(hours: 25));
      await a.sync.run();
      expect(a.cloud.photos, isEmpty);
      expect(a.sync.status.value.cloudBytes, 0);
    });

    test('a photo sent less than 24 h ago stays', () async {
      final id = await sentItem(a);
      await a.items.delete(id);
      await a.items.finishDelete(id);
      a.cloud.now = t0.add(const Duration(hours: 23));
      await a.sync.run();
      expect(a.cloud.photos, hasLength(1));
    });

    test('a photo whose item was deleted less than 24 h ago stays', () async {
      final late = PhotoPhone(start: DateTime.utc(2026, 12, 28, 11));
      addTearDown(late.close);
      final id = await sentItem(late);
      await late.items.delete(id);
      late.cloud.now = DateTime.utc(2026, 12, 28, 12);
      await late.sync.run();
      expect(late.cloud.photos, hasLength(1));
      late.cloud.now = DateTime.utc(2026, 12, 29, 12);
      await late.sync.run();
      expect(late.cloud.photos, isEmpty);
    });

    test('US5-2: an item brought back with undo keeps its photo', () async {
      final id = await sentItem(a);
      await a.items.delete(id);
      await a.items.undoDelete(id);
      a.cloud.now = t0.add(const Duration(days: 3));
      await a.sync.run();
      expect(a.cloud.photos, hasLength(1));
    });

    test('a photo no item mentions stays until it is 24 h old', () async {
      await a.connect();
      final bytes = fakeJpeg(800, 600);
      a.cloud.photos['stranger'] = StoredPhoto(
        bytes,
        sha256.convert(bytes).toString(),
        t0,
      );
      a.cloud.now = t0.add(const Duration(hours: 2));
      await a.sync.run();
      expect(a.cloud.photos, contains('stranger'));
      a.cloud.now = t0.add(const Duration(hours: 25));
      await a.sync.run();
      expect(a.cloud.photos, isEmpty);
    });

    test('with photo backup off, nothing is deleted', () async {
      final id = await sentItem(a);
      await a.items.delete(id);
      await a.items.finishDelete(id);
      await a.shared.setPhotoBackup(false);
      a.cloud.now = t0.add(const Duration(days: 3));
      await a.sync.run();
      expect(a.cloud.photos, hasLength(1));
    });
  });
}
