import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/sync_engine.dart';

import '../support/fake_store.dart';
import '../support/phone.dart';

/// No failure changes or loses local data (FR-015, SC-008).
void main() {
  late FakeStore cloud;
  late Phone me;
  late Phone other;
  late String otherFile;

  setUp(() async {
    cloud = FakeStore();
    me = Phone(cloud);
    other = Phone(cloud, start: DateTime.utc(2026, 12, 22));
    addTearDown(me.close);
    addTearDown(other.close);

    final garage = await me.places.findOrCreate('Garage');
    final id = await me.items.record(const PickedPhoto('/a.jpg'));
    await me.items.move(id, garage.id);
    await me.engine.connect();
    await other.engine.connect();
    otherFile = 'state-${await other.settings.deviceId()}.json.gz';
    // Something new on both sides, so that every step has work to do.
    await other.items.record(const PickedPhoto('/b.jpg'));
    await other.engine.syncOnce();
    await me.items.rename(id, 'Changed here');
  });

  Future<List<Object>> localData() async => [
    ...await me.db.select(me.db.items).get(),
    ...await me.db.select(me.db.places).get(),
  ];

  Future<void> expectUnharmed(
    Future<void> Function() inject,
    SyncProblem problem,
  ) async {
    final before = await localData();
    final lastSync = await me.settings.lastSyncAt();
    final otherBytes = Uint8List.fromList(cloud.files[otherFile]!);

    await inject();
    expect(
      await me.engine.syncOnce(),
      anyOf(SyncResult.failed, SyncResult.done),
    );

    expect(await localData(), before, reason: 'local data unchanged');
    expect(cloud.files[otherFile], otherBytes, reason: 'other file unchanged');
    expect(await me.settings.problem(), problem);
    expect(me.engine.current.problem, problem);
    if (problem != SyncProblem.damagedFile &&
        problem != SyncProblem.newerVersion) {
      expect(await me.settings.lastSyncAt(), lastSync);
    }
  }

  Future<void> expectRecovers() async {
    expect(await me.engine.syncOnce(), SyncResult.done);
    expect(await me.settings.problem(), isNull);
    expect(me.engine.current.problem, isNull);
    await other.engine.syncOnce();
    expect(await me.visibleState(), await other.visibleState());
  }

  test('offline when listing', () async {
    await expectUnharmed(
      () async => cloud.failNext['list'] = CloudFailureKind.offline,
      SyncProblem.offline,
    );
    await expectRecovers();
  });

  test('offline when reading', () async {
    await expectUnharmed(
      () async => cloud.failNext['read'] = CloudFailureKind.offline,
      SyncProblem.offline,
    );
    await expectRecovers();
  });

  test('offline when writing', () async {
    final mine = 'state-${await me.settings.deviceId()}.json.gz';
    final before = Uint8List.fromList(cloud.files[mine]!);
    cloud.failNext['write'] = CloudFailureKind.offline;
    // Reading and merging happen before the write fails; what is merged
    // stays merged, which is the same as a successful merge.
    await me.engine.syncOnce();
    expect(await me.settings.problem(), SyncProblem.offline);
    expect(cloud.files[mine], before);
    await expectRecovers();
  });

  test('a write cut short leaves the cloud file as it was', () async {
    final mine = 'state-${await me.settings.deviceId()}.json.gz';
    final before = Uint8List.fromList(cloud.files[mine]!);
    cloud.cutNextWrite = true;
    await me.engine.syncOnce();
    expect(cloud.files[mine], before);
    expect(await me.settings.problem(), SyncProblem.offline);
    await expectRecovers();
  });

  test('sign-in expired', () async {
    await expectUnharmed(
      () async => me.account.expired = true,
      SyncProblem.signInNeeded,
    );
    await me.account.connect();
    await expectRecovers();
  });

  test('Drive full', () async {
    cloud.failNext['write'] = CloudFailureKind.driveFull;
    await me.engine.syncOnce();
    expect(await me.settings.problem(), SyncProblem.driveFull);
    await expectRecovers();
  });

  test(
    "a damaged file from another phone is skipped; the rest goes on",
    () async {
      await expectUnharmed(
        () async => cloud.damaged.add(otherFile),
        SyncProblem.damagedFile,
      );
      cloud.damaged.clear();
      await expectRecovers();
    },
  );

  test('a file from a newer version is not read nor overwritten', () async {
    final newer = Codec.encode({
      'format': 99,
      'device': 'future',
      'writtenAt': 1,
      'places': <Object>[],
      'items': <Object>[],
    });
    // Take the other phone's valid changes first: only the newer file is
    // left to refuse.
    await me.engine.syncOnce();
    cloud.files['state-future.json.gz'] = newer.bytes;
    await expectUnharmed(() async {}, SyncProblem.newerVersion);
    expect(cloud.files['state-future.json.gz'], newer.bytes);
    cloud.files.remove('state-future.json.gz');
    await expectRecovers();
  });

  test('an error while saving the merge changes nothing', () async {
    await expectUnharmed(
      () => me.db.customStatement(
        'CREATE TEMP TRIGGER boom BEFORE INSERT ON items '
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      ),
      SyncProblem.unknown,
    );
    await me.db.customStatement('DROP TRIGGER boom');
    await expectRecovers();
  });
}
