import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/seal.dart';

void main() {
  final key = DataKey.generate();
  final ring = KeyRing.empty.add(key);
  final gzip = Uint8List.fromList(GZipCodec().encode(utf8.encode('{"a":1}')));
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]);

  group('round trip', () {
    for (final kind in SealKind.values) {
      test('kind ${kind.name}', () {
        final sealed = Seal.seal(gzip, key, kind, 'name-1');
        expect(Seal.open(sealed, ring, kind, 'name-1'), gzip);
      });
    }

    test('an empty plain text', () {
      final sealed = Seal.seal(Uint8List(0), key, SealKind.state, 'x');
      expect(Seal.open(sealed, ring, SealKind.state, 'x'), isEmpty);
    });
  });

  group('layout (data-model.md, Sealed file)', () {
    final sealed = Seal.seal(gzip, key, SealKind.state, 'state-a.json.gz');

    test('starts with WIT1, then the key identity', () {
      expect(ascii.decode(sealed.sublist(0, 4)), 'WIT1');
      expect(sealed.sublist(4, 20), key.id.bytes);
    });

    test('adds exactly 48 bytes (SC-006)', () {
      expect(sealed.length, gzip.length + 48);
      expect(Seal.overhead, 48);
    });

    test('two seals of the same bytes differ: random nonce', () {
      final again = Seal.seal(gzip, key, SealKind.state, 'state-a.json.gz');
      expect(again.sublist(20, 32), isNot(sealed.sublist(20, 32)));
      expect(again, isNot(sealed));
    });

    test('isSealed and keyIdOf', () {
      expect(Seal.isSealed(sealed), isTrue);
      expect(Seal.keyIdOf(sealed), key.id);
      expect(Seal.isSealed(gzip), isFalse);
      expect(Seal.isSealed(jpeg), isFalse);
      expect(Seal.keyIdOf(gzip), isNull);
      expect(Seal.keyIdOf(jpeg), isNull);
      expect(Seal.isSealed(Uint8List.fromList(ascii.encode('WIT'))), isFalse);
    });
  });

  group('refused', () {
    final sealed = Seal.seal(gzip, key, SealKind.photo, 'p1');

    test('a flipped byte anywhere after the magic', () {
      for (var i = 4; i < sealed.length; i++) {
        final copy = Uint8List.fromList(sealed);
        copy[i] ^= 0x01;
        expect(
          () => Seal.open(copy, ring, SealKind.photo, 'p1'),
          // A flip inside the key identity names another key.
          i < 20 ? throwsA(isA<MissingKey>()) : throwsA(isA<DamagedSeal>()),
          reason: 'byte $i',
        );
      }
    });

    test('a truncated file', () {
      for (final length in [0, 3, 20, 47, sealed.length - 1]) {
        expect(
          () =>
              Seal.open(sealed.sublist(0, length), ring, SealKind.photo, 'p1'),
          throwsA(isA<DamagedSeal>()),
          reason: 'length $length',
        );
      }
    });

    test('opened as another kind', () {
      expect(
        () => Seal.open(sealed, ring, SealKind.state, 'p1'),
        throwsA(isA<DamagedSeal>()),
      );
    });

    test('moved to another name', () {
      expect(
        () => Seal.open(sealed, ring, SealKind.photo, 'p2'),
        throwsA(isA<DamagedSeal>()),
      );
    });

    test('plain bytes', () {
      expect(
        () => Seal.open(gzip, ring, SealKind.state, 'x'),
        throwsA(isA<DamagedSeal>()),
      );
    });

    test('an export entry opens only as export, under its own name', () {
      final entry = Seal.seal(gzip, key, SealKind.export, 'data');
      expect(Seal.open(entry, ring, SealKind.export, 'data'), gzip);
      for (final (kind, name) in [
        (SealKind.state, 'data'),
        (SealKind.photo, 'data'),
        (SealKind.export, 'end'),
        (SealKind.export, 'photo:data'),
      ]) {
        expect(
          () => Seal.open(entry, ring, kind, name),
          throwsA(isA<DamagedSeal>()),
          reason: '${kind.name}:$name',
        );
      }
      final state = Seal.seal(gzip, key, SealKind.state, 'data');
      expect(
        () => Seal.open(state, ring, SealKind.export, 'data'),
        throwsA(isA<DamagedSeal>()),
      );
    });

    test('a key missing from the ring is MissingKey, not damage', () {
      final other = DataKey.generate();
      final foreign = Seal.seal(gzip, other, SealKind.state, 'x');
      expect(
        () => Seal.open(foreign, ring, SealKind.state, 'x'),
        throwsA(isA<MissingKey>().having((e) => e.keyId, 'keyId', other.id)),
      );
    });
  });
}
