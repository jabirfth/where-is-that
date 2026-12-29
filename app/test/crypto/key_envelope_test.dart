import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hashlib/hashlib.dart' as hashlib;
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';

import '../support/crypto.dart';

void main() {
  const kdf = FastKdf();
  final passphrase = Passphrase('correct horse battery');

  late KeyEnvelope envelope;
  late DataKey key;
  late RecoveryCode code;

  setUpAll(() async {
    (envelope, key, code) = await KeyEnvelope.create(
      passphrase,
      stamp: 1000,
      kdf: kdf,
    );
  });

  group('create and unlock', () {
    test('the envelope names its key, stamp and revision', () {
      expect(envelope.keyId, key.id);
      expect(envelope.createdAt, 1000);
      expect(envelope.revision, 1000);
      expect(envelope.fileName, 'keys-${key.id.text}-1000.json.gz');
    });

    test('the passphrase and the code open the same key', () async {
      final byPassphrase = await envelope.unlock(passphrase, kdf);
      final byCode = await envelope.unlock(RecoveryCode.parse(code.text), kdf);
      expect(byPassphrase.bytes, key.bytes);
      expect(byCode.bytes, key.bytes);
      expect(byCode.id, key.id);
    });

    test('a wrong passphrase or code is WrongSecret', () async {
      await expectLater(
        envelope.unlock(Passphrase('wrong horse battery'), kdf),
        throwsA(isA<WrongSecret>()),
      );
      await expectLater(
        envelope.unlock(RecoveryCode.generate(), kdf),
        throwsA(isA<WrongSecret>()),
      );
    });

    test('another case or Unicode form does not match', () async {
      await expectLater(
        envelope.unlock(Passphrase('Correct horse battery'), kdf),
        throwsA(isA<WrongSecret>()),
      );
      final (accented, _, _) = await KeyEnvelope.create(
        Passphrase('caf\u00e9 au lait du matin'),
        stamp: 1,
        kdf: kdf,
      );
      await expectLater(
        accented.unlock(Passphrase('cafe\u0301 au lait du matin'), kdf),
        throwsA(isA<WrongSecret>()),
      );
    });

    test('a weak passphrase is refused', () async {
      await expectLater(
        KeyEnvelope.create(Passphrase('too short'), stamp: 1, kdf: kdf),
        throwsA(isA<WeakPassphrase>()),
      );
    });
  });

  group('changes', () {
    test('withPassphrase changes only the passphrase slot', () async {
      final next = await envelope.withPassphrase(
        key,
        Passphrase('a brand new passphrase'),
        revision: 2000,
        kdf: kdf,
      );
      expect(next.createdAt, 1000, reason: 'createdAt never changes');
      expect(next.revision, 2000);
      expect(next.keyId, key.id);
      expect(next.toJson()['recovery'], envelope.toJson()['recovery']);
      expect(
        (await next.unlock(Passphrase('a brand new passphrase'), kdf)).bytes,
        key.bytes,
      );
      expect((await next.unlock(code, kdf)).bytes, key.bytes);
      await expectLater(
        next.unlock(passphrase, kdf),
        throwsA(isA<WrongSecret>()),
      );
    });

    test('withNewRecoveryCode changes only the recovery slot', () async {
      final (next, newCode) = await envelope.withNewRecoveryCode(
        key,
        revision: 3000,
        kdf: kdf,
      );
      expect(next.createdAt, 1000);
      expect(next.revision, 3000);
      expect(newCode.bytes, isNot(code.bytes));
      expect(next.toJson()['passphrase'], envelope.toJson()['passphrase']);
      expect((await next.unlock(newCode, kdf)).bytes, key.bytes);
      expect((await next.unlock(passphrase, kdf)).bytes, key.bytes);
      await expectLater(next.unlock(code, kdf), throwsA(isA<WrongSecret>()));
    });
  });

  group('JSON (data-model.md, Key envelope)', () {
    test('round trip of every field', () async {
      final json = envelope.toJson();
      expect(json['format'], 1);
      expect(json['keyId'], key.id.text);
      expect(json['createdAt'], 1000);
      final p = json['passphrase']! as Map<String, Object?>;
      expect(p['kdf'], 'argon2id');
      expect(p['memoryKiB'], 19456);
      expect(p['iterations'], 2);
      expect(p['parallelism'], 1);
      expect(base64Url.decode(_pad(p['salt']! as String)), hasLength(16));
      expect(base64Url.decode(_pad(p['nonce']! as String)), hasLength(12));
      expect(base64Url.decode(_pad(p['wrapped']! as String)), hasLength(48));
      final r = json['recovery']! as Map<String, Object?>;
      expect(r['kdf'], 'hkdf-sha256');
      expect(base64Url.decode(_pad(r['salt']! as String)), hasLength(16));
      expect(base64Url.decode(_pad(r['nonce']! as String)), hasLength(12));
      expect(base64Url.decode(_pad(r['wrapped']! as String)), hasLength(48));

      final back = KeyEnvelope.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, Object?>,
        revision: 1000,
      );
      expect(back.toJson(), json);
      expect((await back.unlock(passphrase, kdf)).bytes, key.bytes);
      expect((await back.unlock(code, kdf)).bytes, key.bytes);
    });

    Map<String, Object?> changed(void Function(Map<String, Object?>) edit) {
      final json =
          jsonDecode(jsonEncode(envelope.toJson())) as Map<String, Object?>;
      edit(json);
      return json;
    }

    Map<String, Object?> slot(Map<String, Object?> json, String name) =>
        json[name]! as Map<String, Object?>;

    final refusals = <String, void Function(Map<String, Object?>)>{
      'unknown format': (j) => j['format'] = 2,
      'memory below the floor': (j) =>
          slot(j, 'passphrase')['memoryKiB'] = 19455,
      'iterations below the floor': (j) =>
          slot(j, 'passphrase')['iterations'] = 1,
      'parallelism 0': (j) => slot(j, 'passphrase')['parallelism'] = 0,
      'another passphrase KDF': (j) => slot(j, 'passphrase')['kdf'] = 'pbkdf2',
      'another recovery KDF': (j) => slot(j, 'recovery')['kdf'] = 'none',
      'short salt': (j) => slot(j, 'passphrase')['salt'] = 'AAAA',
      'short nonce': (j) => slot(j, 'recovery')['nonce'] = 'AAAA',
      'short wrapped key': (j) => slot(j, 'recovery')['wrapped'] = 'AAAA',
      'missing keyId': (j) => j.remove('keyId'),
      'createdAt not a number': (j) => j['createdAt'] = 'soon',
      'missing slot': (j) => j.remove('recovery'),
    };
    for (final MapEntry(key: reason, value: edit) in refusals.entries) {
      test('refuses $reason', () {
        expect(
          () => KeyEnvelope.fromJson(changed(edit), revision: 1),
          throwsFormatException,
        );
      });
    }

    test('a slot moved to the other place fails', () async {
      final json = changed((j) {
        final p = slot(j, 'passphrase');
        final r = slot(j, 'recovery');
        final wrapped = p['wrapped'];
        p['wrapped'] = r['wrapped'];
        r['wrapped'] = wrapped;
      });
      final moved = KeyEnvelope.fromJson(json, revision: 1);
      await expectLater(
        moved.unlock(passphrase, kdf),
        throwsA(isA<WrongSecret>()),
      );
      await expectLater(moved.unlock(code, kdf), throwsA(isA<WrongSecret>()));
    });

    test('an envelope relabelled with another keyId fails', () async {
      final json = changed((j) => j['keyId'] = KeyId.random().text);
      final relabelled = KeyEnvelope.fromJson(json, revision: 1);
      await expectLater(
        relabelled.unlock(passphrase, kdf),
        throwsA(isA<WrongSecret>()),
      );
    });
  });

  group(
    'recovery key derivation (data-model.md, KeyEnvelope.recovery.info)',
    () {
      test('HKDF-SHA256 over the code bytes, slot salt and fixed info', () {
        final code = RecoveryCode.fromBytes(
          Uint8List.fromList(List.generate(16, (i) => i)),
        );
        final salt = Uint8List.fromList(List.filled(16, 9));
        final id = KeyId(Uint8List.fromList(List.filled(16, 1)));
        final expected = hashlib.sha256
            .hkdf(
              salt: salt,
              info: ascii.encode('wit1:recovery:${id.text}'),
              keyLength: 32,
            )
            .convert(code.bytes)
            .bytes;
        expect(recoveryKey(const FastKdf(), code, salt, id), expected);
        expect(
          recoveryKey(const FastKdf(), code, salt, KeyId.random()),
          isNot(expected),
        );
      });
    },
  );

  group('file names', () {
    test('parse keys- and off- names', () {
      final id = KeyId.random();
      expect(KeyEnvelope.parseFileName('keys-${id.text}-42.json.gz'), (id, 42));
      expect(KeyEnvelope.parseFileName('keys-${id.text}.json.gz'), isNull);
      expect(KeyEnvelope.parseFileName('state-x.json.gz'), isNull);
      expect(offMarkerName(id), 'off-${id.text}.bin');
      expect(parseOffMarkerName('off-${id.text}.bin'), id);
      expect(parseOffMarkerName('off-short.bin'), isNull);
    });
  });
}

String _pad(String s) => s.padRight((s.length + 3) ~/ 4 * 4, '=');
