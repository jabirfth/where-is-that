import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';

void main() {
  group('KeyId', () {
    test('is 16 random bytes', () {
      final a = KeyId.random();
      final b = KeyId.random();
      expect(a.bytes, hasLength(16));
      expect(a, isNot(b));
    });

    test('text is base64url without padding, and reads back', () {
      final id = KeyId.random();
      expect(id.text, hasLength(22));
      expect(id.text, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      expect(KeyId.fromText(id.text), id);
      expect(KeyId.fromText(id.text).hashCode, id.hashCode);
    });

    test('wrong lengths are refused', () {
      expect(() => KeyId(Uint8List(15)), throwsArgumentError);
      expect(() => KeyId.fromText('abc'), throwsFormatException);
      expect(
        () => KeyId.fromText('!!!!!!!!!!!!!!!!!!!!!!'),
        throwsFormatException,
      );
    });
  });

  group('DataKey', () {
    test('is 32 random bytes with its own identity', () {
      final a = DataKey.generate();
      final b = DataKey.generate();
      expect(a.bytes, hasLength(32));
      expect(a.bytes, isNot(b.bytes));
      expect(a.id, isNot(b.id));
    });

    test('toString never shows the key', () {
      final key = DataKey(
        KeyId(Uint8List(16)),
        Uint8List.fromList(List.generate(32, (i) => i + 100)),
      );
      expect(key.toString(), isNot(contains('100')));
      expect(key.toString(), contains(key.id.text));
    });

    test('a key of the wrong length is refused', () {
      expect(() => DataKey(KeyId.random(), Uint8List(31)), throwsArgumentError);
    });
  });

  group('KeyRing', () {
    test('empty ring has no current key', () {
      expect(KeyRing.empty.current, isNull);
      expect(KeyRing.empty.keys, isEmpty);
    });

    test('add makes the key current and keeps the older ones', () {
      final a = DataKey.generate();
      final b = DataKey.generate();
      final ring = KeyRing.empty.add(a).add(b);
      expect(ring.current, b);
      expect(ring.byId(a.id), a);
      expect(ring.byId(b.id), b);
      expect(ring.keys, hasLength(2));
    });

    test('adding a key already held makes it current, without a copy', () {
      final a = DataKey.generate();
      final b = DataKey.generate();
      final ring = KeyRing.empty.add(a).add(b).add(a);
      expect(ring.current, a);
      expect(ring.keys, hasLength(2));
    });

    test(
      'drop removes a key; dropping the current one leaves none current',
      () {
        final a = DataKey.generate();
        final b = DataKey.generate();
        final ring = KeyRing.empty.add(a).add(b);
        expect(ring.drop(a.id).byId(a.id), isNull);
        expect(ring.drop(a.id).current, b);
        expect(ring.drop(b.id).current, isNull);
        expect(ring.drop(b.id).byId(a.id), a);
      },
    );

    test('withoutCurrent keeps the keys and clears the mark', () {
      final a = DataKey.generate();
      final ring = KeyRing.empty.add(a).withoutCurrent();
      expect(ring.current, isNull);
      expect(ring.byId(a.id), a);
    });

    test('JSON round trip', () {
      final a = DataKey.generate();
      final b = DataKey.generate();
      final ring = KeyRing.empty.add(a).add(b);
      final back = KeyRing.fromJson(ring.toJson());
      expect(back.current?.id, b.id);
      expect(back.current?.bytes, b.bytes);
      expect(back.byId(a.id)?.bytes, a.bytes);
    });

    test('JSON with a damaged key is refused', () {
      expect(
        () => KeyRing.fromJson({
          'current': null,
          'keys': [
            {'id': 'nope', 'key': 'nope'},
          ],
        }),
        throwsFormatException,
      );
    });
  });
}
