import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/codec.dart';

void main() {
  final data = <String, Object?>{
    'format': 1,
    'items': [
      {'id': 'b', 'name': 'Drill', 'nameAt': 2},
      {'id': 'a', 'name': 'Zoé', 'nameAt': 1, 'place': null},
    ],
    'device': 'd1',
  };

  test('a round trip gives the data back', () {
    final blob = Codec.encode(data);
    expect(Codec.decode(blob.bytes), data);
  });

  test('the output is gzip', () {
    final bytes = Codec.encode(data).bytes;
    expect(bytes.sublist(0, 2), [0x1f, 0x8b]);
  });

  test('the same data gives the same bytes whatever the key order', () {
    final reordered = <String, Object?>{
      'device': 'd1',
      'items': [
        {'nameAt': 2, 'name': 'Drill', 'id': 'b'},
        {'place': null, 'nameAt': 1, 'id': 'a', 'name': 'Zoé'},
      ],
      'format': 1,
    };
    final a = Codec.encode(data);
    final b = Codec.encode(reordered);
    expect(b.bytes, a.bytes);
    expect(b.hash, a.hash);
  });

  test('the hash and raw size describe the uncompressed JSON', () {
    final blob = Codec.encode(data);
    expect(blob.hash, hasLength(64));
    expect(blob.rawSize, greaterThan(0));
    expect(Codec.encode({...data, 'device': 'd2'}).hash, isNot(blob.hash));
  });

  test('repetitive data is much smaller once compressed', () {
    final big = {
      'items': [
        for (var i = 0; i < 1000; i++)
          {'id': 'item-$i', 'name': 'Thing number $i', 'nameAt': i},
      ],
    };
    final blob = Codec.encode(big);
    expect(blob.bytes.length * 3, lessThan(blob.rawSize));
  });

  group('damaged input raises DamagedFile', () {
    final good = Codec.encode(data).bytes;

    test('truncated', () {
      expect(
        () => Codec.decode(Uint8List.sublistView(good, 0, good.length ~/ 2)),
        throwsA(isA<DamagedFile>()),
      );
    });

    test('a flipped bit', () {
      final flipped = Uint8List.fromList(good);
      flipped[flipped.length ~/ 2] ^= 0x10;
      expect(() => Codec.decode(flipped), throwsA(isA<DamagedFile>()));
    });

    test('not gzip', () {
      expect(
        () => Codec.decode(Uint8List.fromList(utf8.encode('{"a":1}'))),
        throwsA(isA<DamagedFile>()),
      );
    });

    test('gzip of something other than a JSON object', () {
      final notObject = Codec.encodeRawForTest([1, 2, 3]);
      expect(() => Codec.decode(notObject), throwsA(isA<DamagedFile>()));
    });
  });
}
