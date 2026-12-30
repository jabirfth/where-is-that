import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hashlib/hashlib.dart' as hashlib;
import 'package:whereisthat/crypto/kdf.dart';

import '../support/crypto.dart';

Uint8List hex(String text) {
  final clean = text.replaceAll(RegExp(r'\s'), '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2)
      int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

String toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('AES-256-GCM, McGrew and Viega test vectors', () {
    final gcm = DartAesGcm.with256bits();

    test('test case 13: empty text', () {
      final box = gcm.encryptSync(
        const [],
        secretKeyData: SecretKeyData(Uint8List(32)),
        nonce: Uint8List(12),
      );
      expect(toHex(box.mac.bytes), '530f8afbc74536b9a963b4f1c4cb738b');
    });

    test('test case 14: one zero block', () {
      final box = gcm.encryptSync(
        Uint8List(16),
        secretKeyData: SecretKeyData(Uint8List(32)),
        nonce: Uint8List(12),
      );
      expect(toHex(box.cipherText), 'cea7403d4d606b6e074ec5d3baf39d18');
      expect(toHex(box.mac.bytes), 'd0d1c8a799996bf0265b98b5d48ab919');
    });

    test('test case 16: associated data', () {
      final key = hex(
        'feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308',
      );
      final box = gcm.encryptSync(
        hex(
          'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
          '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39',
        ),
        secretKeyData: SecretKeyData(key),
        nonce: hex('cafebabefacedbaddecaf888'),
        aad: hex('feedfacedeadbeeffeedfacedeadbeefabaddad2'),
      );
      expect(
        toHex(box.cipherText),
        '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
        '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662',
      );
      expect(toHex(box.mac.bytes), '76fc6ece0f4e1768cddf8853bb2d551b');
    });
  });

  test('Argon2id, RFC 9106 section 5.3', () {
    final tag = hashlib.Argon2(
      type: hashlib.Argon2Type.argon2id,
      iterations: 3,
      memorySizeKB: 32,
      parallelism: 4,
      hashLength: 32,
      salt: List.filled(16, 2),
      key: List.filled(8, 3),
      personalization: List.filled(12, 4),
    ).convert(List.filled(32, 1));
    expect(
      tag.hex(),
      '0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659',
    );
  });

  test('HKDF-SHA256, RFC 5869 test case 1', () {
    final okm = hashlib.sha256
        .hkdf(
          salt: hex('000102030405060708090a0b0c'),
          info: hex('f0f1f2f3f4f5f6f7f8f9'),
          keyLength: 42,
        )
        .convert(List.filled(22, 0x0b));
    expect(
      okm.hex(),
      '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf'
      '34007208d5b887185865',
    );
  });

  group('StandardKdf', () {
    const kdf = StandardKdf(apart: runInPlaceForTest);

    test('argon2id matches hashlib with the same parameters', () async {
      final salt = List.filled(16, 7);
      const params = Argon2Params.standard;
      final ours = await kdf.argon2id([1, 2, 3], salt, params);
      final theirs = hashlib.Argon2(
        type: hashlib.Argon2Type.argon2id,
        iterations: params.iterations,
        memorySizeKB: params.memoryKiB,
        parallelism: params.parallelism,
        hashLength: 32,
        salt: salt,
      ).convert([1, 2, 3]);
      expect(ours, theirs.bytes);
      expect(ours, hasLength(32));
    });

    test('hkdf gives 32 bytes, as RFC 5869 with SHA-256', () {
      final ikm = List.filled(22, 0x0b);
      final salt = hex('000102030405060708090a0b0c');
      final info = hex('f0f1f2f3f4f5f6f7f8f9');
      expect(
        toHex(kdf.hkdf(ikm, salt, info)),
        '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf',
      );
    });
  });

  group('Argon2Params', () {
    test('the standard profile is the OWASP baseline', () {
      expect(Argon2Params.standard.memoryKiB, 19456);
      expect(Argon2Params.standard.iterations, 2);
      expect(Argon2Params.standard.parallelism, 1);
      expect(Argon2Params.standard.meetsFloor, isTrue);
    });

    test('anything below the floor is refused', () {
      expect(
        const Argon2Params(
          memoryKiB: 19455,
          iterations: 2,
          parallelism: 1,
        ).meetsFloor,
        isFalse,
      );
      expect(
        const Argon2Params(
          memoryKiB: 19456,
          iterations: 1,
          parallelism: 1,
        ).meetsFloor,
        isFalse,
      );
      expect(
        const Argon2Params(
          memoryKiB: 65536,
          iterations: 3,
          parallelism: 1,
        ).meetsFloor,
        isTrue,
      );
    });
  });
}
