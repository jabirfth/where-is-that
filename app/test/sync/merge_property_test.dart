import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/merge.dart';
import 'package:whereisthat/sync/snapshot.dart';

/// Randomised checks of the merge: simulated phones edit offline, then
/// their snapshots are merged in random orders (SC-003).
void main() {
  const fixedSeeds = [1, 2, 3, 42, 2026, 31337];
  final randomSeed = DateTime.now().microsecondsSinceEpoch % 1000000;
  const casesPerSeed = 90;

  for (final seed in [...fixedSeeds, randomSeed]) {
    test('seed $seed: order-independent, idempotent, convergent, nothing '
        'lost, no loop', () {
      final random = Random(seed);
      for (var run = 0; run < casesPerSeed; run++) {
        final reason = 'seed $seed, run $run';
        final phones = _simulate(random);
        final snapshots = [for (final p in phones) p.snapshot()];

        final merged = merge(snapshots, device: 'm', writtenAt: 0);
        final shuffled = [...snapshots]..shuffle(random);
        expect(
          merge(shuffled, device: 'm', writtenAt: 0),
          merged,
          reason: '$reason: order',
        );
        expect(
          merge([merged], device: 'm', writtenAt: 0),
          merged,
          reason: '$reason: twice',
        );
        for (final s in snapshots) {
          expect(
            merge([merged, s], device: 'm', writtenAt: 0),
            merged,
            reason: '$reason: merged again with ${s.device}',
          );
        }
        _checkNothingLost(snapshots, merged, reason);
        _checkNoLoop(merged, reason);
        _checkConvergence(snapshots, random, reason);
      }
    });
  }
}

/// Phones sync with each other in random order, each merging what it has
/// with a random other phone's latest file, until all hold the same state.
void _checkConvergence(List<Snapshot> start, Random random, String reason) {
  final states = [...start];
  for (var round = 0; round < 50; round++) {
    final i = random.nextInt(states.length);
    final j = random.nextInt(states.length);
    states[i] = merge(
      [states[i], states[j]],
      device: states[i].device,
      writtenAt: 0,
    );
  }
  // Then everyone syncs with everyone, twice.
  for (var pass = 0; pass < 2; pass++) {
    for (var i = 0; i < states.length; i++) {
      states[i] = merge(states, device: states[i].device, writtenAt: 0);
    }
  }
  final first = states.first;
  for (final s in states.skip(1)) {
    expect(s.places, first.places, reason: '$reason: places converge');
    expect(s.items, first.items, reason: '$reason: items converge');
  }
}

void _checkNothingLost(List<Snapshot> inputs, Snapshot merged, String reason) {
  for (final s in inputs) {
    expect(
      merged.items.keys.toSet().containsAll(s.items.keys),
      isTrue,
      reason: '$reason: item missing',
    );
    expect(
      merged.places.keys.toSet().containsAll(s.places.keys),
      isTrue,
      reason: '$reason: place missing',
    );
  }
  for (final item in merged.items.values) {
    if (item.isPurged || item.deleted || item.place == null) continue;
    final place = merged.places[item.place];
    expect(place, isNotNull, reason: '$reason: item in unknown place');
    expect(place!.deleted, isFalse, reason: '$reason: item in removed place');
  }
  for (final place in merged.places.values) {
    if (place.deleted || place.parent == null) continue;
    expect(
      merged.places[place.parent]?.deleted,
      isFalse,
      reason: '$reason: live place under a removed or unknown place',
    );
  }
}

void _checkNoLoop(Snapshot merged, String reason) {
  for (final start in merged.places.values) {
    if (start.deleted) continue;
    final seen = <String>{};
    String? current = start.id;
    while (current != null) {
      expect(seen.add(current), isTrue, reason: '$reason: loop at $current');
      current = merged.places[current]!.parent;
    }
  }
}

/// A phone in the simulation: a snapshot it edits, and its own clock.
class _Phone {
  _Phone(
    this.name,
    Map<String, PlaceRecord> places,
    Map<String, ItemRecord> items,
    this._clock,
  ) : places = {...places},
      items = {...items};

  final String name;
  final Map<String, PlaceRecord> places;
  final Map<String, ItemRecord> items;
  int _clock;

  int stamp() => _clock += 1 + _clockJitter;
  int _clockJitter = 0;

  Snapshot snapshot() =>
      Snapshot(device: name, writtenAt: 0, places: places, items: items);

  Iterable<String> get livePlaces =>
      places.values.where((p) => !p.deleted).map((p) => p.id);

  Iterable<String> get liveItems =>
      items.values.where((i) => !i.deleted && !i.isPurged).map((i) => i.id);

  bool contains(String ancestor, String id) {
    String? current = id;
    final seen = <String>{};
    while (current != null && seen.add(current)) {
      if (current == ancestor) return true;
      current = places[current]?.parent;
    }
    return false;
  }

  /// One random action the app allows, as the repositories record it.
  void act(Random random, int counter) {
    final live = livePlaces.toList()..sort();
    final liveItemIds = liveItems.toList()..sort();
    String? anyPlace() => live.isEmpty || random.nextInt(4) == 0
        ? null
        : live[random.nextInt(live.length)];
    final now = stamp();
    switch (random.nextInt(9)) {
      case 0: // record an item
        final id = '$name-i$counter';
        items[id] = ItemRecord(
          id: id,
          createdAt: now,
          photo: id,
          name: null,
          nameAt: now,
          place: anyPlace(),
          placeAt: now,
          deleted: false,
          deletedAt: now,
        );
      case 1: // create a place
        final id = '$name-p$counter';
        places[id] = PlaceRecord(
          id: id,
          name: 'Place $counter',
          nameAt: now,
          parent: anyPlace(),
          parentAt: now,
          deleted: false,
          deletedAt: now,
          lastUsedAt: now,
        );
      case 2 when liveItemIds.isNotEmpty: // rename an item
        final item = items[liveItemIds[random.nextInt(liveItemIds.length)]]!;
        items[item.id] = _withItem(
          item,
          name: 'N${random.nextInt(5)}',
          nameAt: now,
        );
      case 3 when liveItemIds.isNotEmpty: // move an item
        final item = items[liveItemIds[random.nextInt(liveItemIds.length)]]!;
        items[item.id] = _withItem(item, place: anyPlace(), placeAt: now);
      case 4 when liveItemIds.isNotEmpty: // delete an item
        final item = items[liveItemIds[random.nextInt(liveItemIds.length)]]!;
        items[item.id] = random.nextBool()
            ? ItemRecord.purged(id: item.id, deletedAt: now)
            : _withItem(item, deleted: true, deletedAt: now);
      case 5: // undo a delete not yet final
        final deleted = items.values
            .where((i) => i.deleted && !i.isPurged)
            .toList();
        if (deleted.isEmpty) return;
        final item = deleted[random.nextInt(deleted.length)];
        items[item.id] = _withItem(item, deleted: false, deletedAt: now);
      case 6 when live.isNotEmpty: // rename a place
        final place = places[live[random.nextInt(live.length)]]!;
        places[place.id] = place.copyWith(
          name: 'R${random.nextInt(5)}',
          nameAt: now,
        );
      case 7 when live.isNotEmpty: // move a place, never into itself
        final place = places[live[random.nextInt(live.length)]]!;
        final target = anyPlace();
        if (target != null && contains(place.id, target)) return;
        places[place.id] = place.copyWith(parent: () => target, parentAt: now);
      case 8 when live.isNotEmpty: // remove a place; its contents move up
        final place = places[live[random.nextInt(live.length)]]!;
        for (final child in places.values.toList()) {
          if (child.parent == place.id) {
            places[child.id] = child.copyWith(
              parent: () => place.parent,
              parentAt: now,
            );
          }
        }
        for (final item in items.values.toList()) {
          if (!item.isPurged && item.place == place.id) {
            items[item.id] = _withItem(item, place: place.parent, placeAt: now);
          }
        }
        places[place.id] = place.copyWith(deleted: true, deletedAt: now);
      default:
        return;
    }
  }
}

const _keep = Object();

ItemRecord _withItem(
  ItemRecord item, {
  Object? name = _keep,
  int? nameAt,
  Object? place = _keep,
  int? placeAt,
  bool? deleted,
  int? deletedAt,
}) => ItemRecord(
  id: item.id,
  createdAt: item.createdAt!,
  photo: item.photo,
  name: identical(name, _keep) ? item.name : name as String?,
  nameAt: nameAt ?? item.nameAt!,
  place: identical(place, _keep) ? item.place : place as String?,
  placeAt: placeAt ?? item.placeAt!,
  deleted: deleted ?? item.deleted,
  deletedAt: deletedAt ?? item.deletedAt,
);

/// 3 to 5 phones that share a starting state, then edit offline.
List<_Phone> _simulate(Random random) {
  final base = _Phone('base', {}, {}, 0);
  for (var i = 0; i < 15; i++) {
    base.act(random, i);
  }
  final count = 3 + random.nextInt(3);
  final phones = [
    for (var i = 0; i < count; i++)
      _Phone(
        'phone$i',
        base.places,
        base.items,
        base._clock + random.nextInt(50),
      ).._clockJitter = random.nextInt(3),
  ];
  for (final phone in phones) {
    final actions = random.nextInt(12);
    for (var i = 0; i < actions; i++) {
      phone.act(random, 100 + i);
    }
  }
  return phones;
}
