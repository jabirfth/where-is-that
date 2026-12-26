import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/photo_source.dart';

import '../support/fake_store.dart';
import '../support/phone.dart';

/// User Story 3: two phones with their own databases share one cloud
/// folder, edit offline, then sync until nothing changes.
void main() {
  late FakeStore cloud;
  late Phone a;
  late Phone b;

  setUp(() async {
    cloud = FakeStore();
    a = Phone(cloud);
    // B's clock is 3 minutes ahead: a small, realistic difference.
    b = Phone(cloud, start: DateTime.utc(2026, 12, 21, 12, 3));
    addTearDown(a.close);
    addTearDown(b.close);
  });

  Future<void> syncUntilStable(List<Phone> phones) async {
    for (var round = 0; round < 3; round++) {
      for (final phone in phones) {
        await phone.engine.syncOnce();
      }
    }
  }

  /// Both connected, sharing "Garage" with "Drill" and "Saw" in it.
  Future<({String garage, String drill, String saw})> shared() async {
    final garage = await a.places.findOrCreate('Garage');
    final drill = await a.items.record(const PickedPhoto('/d.jpg'));
    await a.items.rename(drill, 'Drill');
    await a.items.move(drill, garage.id);
    final saw = await a.items.record(const PickedPhoto('/s.jpg'));
    await a.items.rename(saw, 'Saw');
    await a.engine.connect();
    await b.engine.connect();
    return (garage: garage.id, drill: drill, saw: saw);
  }

  test('US3-1, US3-2: changes on one phone appear on the other', () async {
    final s = await shared();
    final attic = await b.places.findOrCreate('Attic');
    await b.items.move(s.drill, attic.id);
    await b.places.rename(s.garage, 'Workshop');
    await syncUntilStable([b, a]);
    final drill = await a.items.watchItem(s.drill).first;
    expect(drill!.placePath, ['Attic']);
    final tree = await a.places.watchTree().first;
    expect(tree.path(s.garage), ['Workshop']);
    expect(await a.visibleState(), await b.visibleState());
  });

  test(
    'the photo backup choice is shared, and the later change wins',
    () async {
      await shared();
      await a.shared.setPhotoBackup(true);
      await syncUntilStable([a, b]);
      expect(await b.shared.photoBackup(), isTrue);

      // Both change it offline; B's change is the later one.
      await a.shared.setPhotoBackup(false);
      await b.shared.setPhotoBackup(true);
      await syncUntilStable([a, b]);
      expect(await a.shared.photoBackup(), isTrue);
      expect(await b.shared.photoBackup(), isTrue);
    },
  );

  test('US3-3, US3-4: offline edits from both phones all arrive; a rename '
      'on A and a move on B both survive', () async {
    final s = await shared();
    // Offline on both phones.
    await a.items.rename(s.drill, 'Cordless drill');
    final newOnA = await a.items.record(const PickedPhoto('/n.jpg'));
    final attic = await b.places.findOrCreate('Attic');
    await b.items.move(s.drill, attic.id);
    await b.items.rename(s.saw, 'Hand saw');

    await syncUntilStable([a, b]);
    for (final phone in [a, b]) {
      final drill = await phone.items.watchItem(s.drill).first;
      expect(drill!.name, 'Cordless drill');
      expect(drill.placePath, ['Attic']);
      expect((await phone.items.watchItem(s.saw).first)!.name, 'Hand saw');
      expect(await phone.items.watchItem(newOnA).first, isNotNull);
    }
    expect(await a.visibleState(), await b.visibleState());
  });

  test('US3-5: deleted on one phone, changed earlier on the other: the '
      'deletion wins on both; changed later: the item stays', () async {
    final s = await shared();
    // A's clock is behind B's, so A's rename is the earlier change.
    await a.items.rename(s.saw, 'Old saw');
    await b.items.delete(s.saw);
    await b.items.finishDelete(s.saw);
    await syncUntilStable([a, b]);
    expect(await a.items.watchItem(s.saw).first, isNull);
    expect(await a.visibleState(), await b.visibleState());

    // Deleted on A, renamed afterwards on B: the item comes back.
    await a.items.delete(s.drill);
    await a.items.finishDelete(s.drill);
    await b.items.rename(s.drill, 'Still here');
    await syncUntilStable([a, b]);
    for (final phone in [a, b]) {
      final drill = await phone.items.watchItem(s.drill).first;
      expect(drill?.name, 'Still here');
    }
    expect(await a.visibleState(), await b.visibleState());
  });

  test('US3-6: a place removed on A while B put an item in it: the item '
      'is not lost', () async {
    final s = await shared();
    final box = await a.places.findOrCreate('Box', parentId: s.garage);
    await syncUntilStable([a, b]);
    // Offline.
    await a.places.remove(box.id);
    await b.items.move(s.saw, box.id);
    await syncUntilStable([b, a]);
    for (final phone in [a, b]) {
      final saw = await phone.items.watchItem(s.saw).first;
      expect(saw, isNotNull);
      expect(saw!.placePath, ['Garage']);
    }
    expect(await a.visibleState(), await b.visibleState());
  });

  test('US3-7: an item from the other phone shows a placeholder', () async {
    await shared();
    final id = await b.items.record(const PickedPhoto('/b.jpg'));
    await syncUntilStable([b, a]);
    expect((await a.items.watchItem(id).first)!.photoFile, isNull);
    expect((await b.items.watchItem(id).first)!.photoFile, isNotNull);
  });

  test('FR-010: each phone writes only its own file', () async {
    await shared();
    await a.items.record(const PickedPhoto('/x.jpg'));
    await b.items.record(const PickedPhoto('/y.jpg'));
    await syncUntilStable([a, b]);
    final aFile = 'state-${await a.settings.deviceId()}.json.gz';
    final bFile = 'state-${await b.settings.deviceId()}.json.gz';
    expect(cloud.files.keys.toSet(), {aFile, bFile});
    expect(cloud.calls.where((c) => c.startsWith('write:')).toSet(), {
      'write:$aFile',
      'write:$bFile',
    });
  });

  test('random offline edits on both phones, synced in random orders, end '
      'identical', () async {
    final s = await shared();
    final random = Random(7);
    for (var round = 0; round < 5; round++) {
      for (final phone in [a, b]) {
        for (var i = 0; i < 4; i++) {
          await _randomEdit(phone, random, s.garage);
        }
      }
      final order = random.nextBool() ? [a, b] : [b, a];
      await order.first.engine.syncOnce();
      if (random.nextBool()) await order.last.engine.syncOnce();
    }
    await syncUntilStable([a, b]);
    expect(await a.visibleState(), await b.visibleState());
  });
}

Future<void> _randomEdit(Phone phone, Random random, String garage) async {
  final live = await phone.items.watchRecent().first;
  final places = (await phone.places.watchTree().first).places.toList();
  switch (random.nextInt(5)) {
    case 0:
      await phone.items.record(const PickedPhoto('/r.jpg'));
    case 1 when live.isNotEmpty:
      await phone.items.rename(
        live[random.nextInt(live.length)].id,
        'Name ${random.nextInt(9)}',
      );
    case 2 when live.isNotEmpty && places.isNotEmpty:
      await phone.items.move(
        live[random.nextInt(live.length)].id,
        places[random.nextInt(places.length)].id,
      );
    case 3 when live.isNotEmpty:
      await phone.items.delete(live[random.nextInt(live.length)].id);
    case 4:
      await phone.places.findOrCreate(
        'Box ${random.nextInt(4)}',
        parentId: random.nextBool() ? garage : null,
      );
  }
}
