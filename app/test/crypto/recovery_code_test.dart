import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/secret.dart';

void main() {
  group('RecoveryCode (data-model.md, Validation rules)', () {
    test('128 random bits', () {
      final a = RecoveryCode.generate();
      final b = RecoveryCode.generate();
      expect(a.bytes, hasLength(16));
      expect(a.bytes, isNot(b.bytes));
    });

    test('26 Crockford base32 characters in groups of 4', () {
      final code = RecoveryCode.generate();
      final text = code.text;
      expect(
        text,
        matches(RegExp(r'^([0-9A-HJKMNP-TV-Z]{4}-){6}[0-9A-HJKMNP-TV-Z]{2}$')),
      );
      expect(text.replaceAll('-', ''), hasLength(26));
    });

    test('known value', () {
      final zero = RecoveryCode.fromBytes(Uint8List(16));
      expect(zero.text, '0000-0000-0000-0000-0000-0000-00');
      final ones = RecoveryCode.fromBytes(
        Uint8List.fromList(List.filled(16, 0xFF)),
      );
      // 128 one bits after two zero bits: 7 then 25 times Z.
      expect(ones.text.replaceAll('-', ''), '7${'Z' * 25}');
    });

    test('round trip', () {
      for (var i = 0; i < 50; i++) {
        final code = RecoveryCode.generate();
        expect(RecoveryCode.parse(code.text).bytes, code.bytes);
      }
    });

    test('input ignores spaces, dashes and case; O, I, L read as 0, 1, 1', () {
      final code = RecoveryCode.generate();
      final plain = code.text.replaceAll('-', '');
      final messy =
          ' ${plain.substring(0, 5).toLowerCase()} - ${plain.substring(5)}  ';
      expect(RecoveryCode.parse(messy).bytes, code.bytes);

      final zero = RecoveryCode.fromBytes(Uint8List(16));
      expect(RecoveryCode.parse('oOoO ${'0' * 22}').bytes, zero.bytes);
      final withOnes = RecoveryCode.parse('${'0' * 25}1');
      expect(RecoveryCode.parse('${'0' * 25}I').bytes, withOnes.bytes);
      expect(RecoveryCode.parse('${'0' * 25}l').bytes, withOnes.bytes);
    });

    test('wrong length or character is refused', () {
      expect(() => RecoveryCode.parse('0' * 25), throwsFormatException);
      expect(() => RecoveryCode.parse('0' * 27), throwsFormatException);
      expect(() => RecoveryCode.parse('${'0' * 25}U'), throwsFormatException);
      expect(() => RecoveryCode.parse('${'0' * 25}!'), throwsFormatException);
      // More than 128 bits: the first character must be 0 to 7.
      expect(() => RecoveryCode.parse('8${'0' * 25}'), throwsFormatException);
    });

    test('looksLikeCode tells a code from a passphrase', () {
      expect(RecoveryCode.looksLikeCode(RecoveryCode.generate().text), isTrue);
      expect(RecoveryCode.looksLikeCode('correct horse battery'), isFalse);
    });
  });

  group('Passphrase (data-model.md, Validation rules)', () {
    test('11 characters are refused with the reason', () {
      expect(Passphrase.check('abcdefghijk'), PassphraseProblem.tooShort);
      expect(Passphrase.check('abcdefghijkl'), isNull);
    });

    test('outer spaces are trimmed before counting', () {
      expect(Passphrase.check('  abcdefghijk  '), PassphraseProblem.tooShort);
      expect(
        Passphrase('  abcdefghijkl ').bytes,
        Passphrase('abcdefghijkl').bytes,
      );
    });

    test('characters, not bytes, are counted', () {
      expect(Passphrase.check('ééééééééééé'), PassphraseProblem.tooShort);
      expect(Passphrase.check('éééééééééééé'), isNull);
    });

    test('the exact UTF-8 bytes are used, with no case folding', () {
      expect(
        Passphrase('Abcdefghijkl').bytes,
        isNot(Passphrase('abcdefghijkl').bytes),
      );
    });

    test('toString never shows the text', () {
      expect(
        Passphrase('my secret passphrase').toString(),
        isNot(contains('secret')),
      );
      expect(RecoveryCode.generate().toString(), isNot(contains('-')));
    });

    test('a weak passphrase cannot be made', () {
      expect(() => Passphrase.strong('short'), throwsA(isA<WeakPassphrase>()));
      expect(
        Passphrase.strong('long enough phrase').text,
        'long enough phrase',
      );
    });
  });

  test('Secret.parse picks a recovery code or a passphrase', () {
    final code = RecoveryCode.generate();
    expect(Secret.parse(code.text), isA<RecoveryCode>());
    expect(Secret.parse(code.text.toLowerCase()), isA<RecoveryCode>());
    expect(Secret.parse('some passphrase'), isA<Passphrase>());
  });
}
