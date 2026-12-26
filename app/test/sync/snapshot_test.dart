import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';

void main() {
  const place = PlaceRecord(
    id: 'p1',
    name: 'Box 3',
    nameAt: 1,
    parent: 'p0',
    parentAt: 2,
    deleted: false,
    deletedAt: 3,
    lastUsedAt: 4,
  );
  const item = ItemRecord(
    id: 'i1',
    createdAt: 1,
    photo: 'ph1',
    name: 'Drill',
    nameAt: 2,
    place: 'p1',
    placeAt: 3,
    deleted: false,
    deletedAt: 4,
  );
  const unnamed = ItemRecord(
    id: 'i2',
    createdAt: 5,
    nameAt: 6,
    placeAt: 6,
    deleted: false,
    deletedAt: 6,
  );
  const purged = ItemRecord.purged(id: 'i3', deletedAt: 9);

  final snapshot = Snapshot(
    device: 'd1',
    writtenAt: 100,
    places: {place.id: place},
    items: {item.id: item, unnamed.id: unnamed, purged.id: purged},
    settings: {'k': const SettingRecord(key: 'k', value: 'v', at: 7)},
  );

  test('a JSON round trip gives the same snapshot', () {
    final back = Snapshot.fromJson(snapshot.toJson());
    expect(back, snapshot);
  });

  test('it survives the codec', () {
    final back = Snapshot.fromJson(
      Codec.decode(Codec.encode(snapshot.toJson()).bytes),
    );
    expect(back, snapshot);
  });

  test('the file layout follows data-model.md', () {
    final json = snapshot.toJson();
    expect(json['format'], Snapshot.currentFormat);
    expect(json['device'], 'd1');
    expect(json['writtenAt'], 100);
    expect((json['places']! as List).single, {
      'id': 'p1',
      'name': 'Box 3',
      'nameAt': 1,
      'parent': 'p0',
      'parentAt': 2,
      'deleted': false,
      'deletedAt': 3,
      'lastUsedAt': 4,
    });
    final items = json['items']! as List;
    expect(items.map((i) => (i as Map)['id']), ['i1', 'i2', 'i3']);
    expect(items.first, {
      'id': 'i1',
      'createdAt': 1,
      'photo': 'ph1',
      'name': 'Drill',
      'nameAt': 2,
      'place': 'p1',
      'placeAt': 3,
      'deleted': false,
      'deletedAt': 4,
    });
  });

  test('a purged item carries only its id and deletion', () {
    final items = snapshot.toJson()['items']! as List;
    expect(items.last, {'id': 'i3', 'deleted': true, 'deletedAt': 9});
    expect(purged.isPurged, isTrue);
    expect(item.isPurged, isFalse);
    expect(unnamed.isPurged, isFalse);
  });

  test('a higher format is reported as NewerFormat', () {
    final json = {...snapshot.toJson(), 'format': Snapshot.currentFormat + 1};
    expect(
      () => Snapshot.fromJson(json),
      throwsA(isA<NewerFormat>().having((e) => e.format, 'format', 2)),
    );
  });

  test('a missing or mistyped field is reported as DamagedFile', () {
    final noDevice = snapshot.toJson()..remove('device');
    expect(() => Snapshot.fromJson(noDevice), throwsA(isA<DamagedFile>()));

    final badPlace = snapshot.toJson()
      ..['places'] = [
        {'id': 'p1', 'name': 3},
      ];
    expect(() => Snapshot.fromJson(badPlace), throwsA(isA<DamagedFile>()));

    final badItem = snapshot.toJson()
      ..['items'] = [
        {'id': 'i1', 'deleted': 'yes', 'deletedAt': 1},
      ];
    expect(() => Snapshot.fromJson(badItem), throwsA(isA<DamagedFile>()));
  });
}
