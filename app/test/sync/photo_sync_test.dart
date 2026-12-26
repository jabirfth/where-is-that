import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/local_settings.dart';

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
}
