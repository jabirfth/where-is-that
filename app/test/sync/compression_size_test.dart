import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';

/// SC-005: the uploaded file is at most one third of the raw data.
void main() {
  test('1,000 realistic items compress to at most a third', () {
    final random = Random(3);
    const uuid = Uuid();
    const things = [
      'winter scarf',
      'passport',
      'spare keys',
      'drill',
      'tent',
      'charger',
      'birth certificate',
      'ski gloves',
      'printer ink',
      'sewing kit',
      'tax papers 2025',
      'camera lens',
      'christmas lights',
      'hdmi cable',
    ];
    const colours = ['blue', 'red', 'old', 'small', 'big', 'black', ''];
    const rooms = [
      'Kitchen',
      'Garage',
      'Attic',
      'Bedroom',
      'Office',
      'Cellar',
      'Living room',
      'Bathroom',
    ];
    const spots = ['Top shelf', 'Drawer 1', 'Drawer 2', 'Blue box', 'Closet'];
    var stamp = 1798761600000; // 2027-01-01
    int next() => stamp += random.nextInt(600000);

    final places = <String, PlaceRecord>{};
    final roomIds = <String>[];
    for (final room in rooms) {
      final id = uuid.v4();
      roomIds.add(id);
      places[id] = PlaceRecord(
        id: id,
        name: room,
        nameAt: next(),
        parent: null,
        parentAt: stamp,
        deleted: false,
        deletedAt: stamp,
        lastUsedAt: next(),
      );
      for (final spot in spots) {
        final spotId = uuid.v4();
        places[spotId] = PlaceRecord(
          id: spotId,
          name: spot,
          nameAt: next(),
          parent: id,
          parentAt: stamp,
          deleted: false,
          deletedAt: stamp,
          lastUsedAt: next(),
        );
      }
    }
    final placeIds = places.keys.toList();
    final items = <String, ItemRecord>{};
    for (var i = 0; i < 1000; i++) {
      final id = uuid.v4();
      final created = next();
      final colour = colours[random.nextInt(colours.length)];
      final thing = things[random.nextInt(things.length)];
      items[id] = ItemRecord(
        id: id,
        createdAt: created,
        photo: uuid.v4(),
        name: random.nextInt(10) == 0 ? null : '$colour $thing'.trim(),
        nameAt: created + random.nextInt(60000),
        place: placeIds[random.nextInt(placeIds.length)],
        placeAt: created + random.nextInt(60000),
        deleted: random.nextInt(20) == 0,
        deletedAt: created,
      );
    }
    final json = Snapshot(
      device: uuid.v4(),
      writtenAt: next(),
      places: places,
      items: items,
    ).toJson();

    final raw = utf8.encode(jsonEncode(json)).length;
    final blob = Codec.encode(json);
    // ignore: avoid_print
    print(
      'raw $raw bytes, compressed ${blob.bytes.length} bytes '
      '(${(100 * blob.bytes.length / raw).toStringAsFixed(1)} %)',
    );
    expect(blob.rawSize, raw);
    expect(blob.bytes.length, lessThanOrEqualTo(raw / 3));
  });
}
