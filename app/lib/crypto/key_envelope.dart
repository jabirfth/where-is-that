import 'dart:convert';
import 'dart:typed_data';

import 'data_key.dart';
import 'kdf.dart';
import 'seal.dart';
import 'secret.dart';

export 'secret.dart';

/// The passphrase or recovery code does not open the envelope.
class WrongSecret implements Exception {
  const WrongSecret();

  @override
  String toString() => 'WrongSecret';
}

/// `off-<keyId>.bin` (data-model.md, "Off marker").
String offMarkerName(KeyId id) => 'off-${id.text}.bin';

KeyId? parseOffMarkerName(String name) {
  final match = RegExp(r'^off-([A-Za-z0-9_-]{22})\.bin$').firstMatch(name);
  if (match == null) return null;
  try {
    return KeyId.fromText(match[1]!);
  } on FormatException {
    return null;
  }
}

/// The key that wraps the data key in the recovery slot (data-model.md,
/// KeyEnvelope.recovery.info).
Uint8List recoveryKey(Kdf kdf, RecoveryCode code, Uint8List salt, KeyId id) =>
    kdf.hkdf(code.bytes, salt, ascii.encode('wit1:recovery:${id.text}'));

enum _Slot { passphrase, recovery }

final class _Wrapped {
  const _Wrapped(this.salt, this.nonce, this.wrapped);

  final Uint8List salt;
  final Uint8List nonce;
  final Uint8List wrapped;
}

/// The data key wrapped under the passphrase (Argon2id) and under the
/// recovery code (HKDF), stored in the cloud as
/// `keys-<keyId>-<revision>.json.gz` (data-model.md, "Key envelope").
final class KeyEnvelope {
  const KeyEnvelope._({
    required this.keyId,
    required this.createdAt,
    required this.revision,
    required this.params,
    required this._passphrase,
    required this._recovery,
  });

  static const format = 1;

  /// A new data key, its envelope and the recovery code to show once.
  /// Throws [WeakPassphrase].
  static Future<(KeyEnvelope, DataKey, RecoveryCode)> create(
    Passphrase passphrase, {
    required int stamp,
    required Kdf kdf,
  }) async {
    if (!passphrase.isStrong) {
      throw WeakPassphrase(Passphrase.check(passphrase.text)!);
    }
    final key = DataKey.generate();
    final code = RecoveryCode.generate();
    const params = Argon2Params.standard;
    final envelope = KeyEnvelope._(
      keyId: key.id,
      createdAt: stamp,
      revision: stamp,
      params: params,
      passphrase: await _wrapByPassphrase(kdf, key, passphrase, params),
      recovery: _wrapByCode(kdf, key, code),
    );
    return (envelope, key, code);
  }

  /// Reads [toJson]. Throws [FormatException] on anything unexpected,
  /// including KDF costs below the floor.
  factory KeyEnvelope.fromJson(
    Map<String, Object?> json, {
    required int revision,
  }) {
    try {
      if (json['format'] != format) {
        throw FormatException('unknown format ${json['format']}');
      }
      final keyId = KeyId.fromText(json['keyId']! as String);
      final createdAt = json['createdAt']! as int;
      final p = json['passphrase']! as Map<String, Object?>;
      final r = json['recovery']! as Map<String, Object?>;
      if (p['kdf'] != 'argon2id') throw const FormatException('passphrase kdf');
      if (r['kdf'] != 'hkdf-sha256') {
        throw const FormatException('recovery kdf');
      }
      final params = Argon2Params(
        memoryKiB: p['memoryKiB']! as int,
        iterations: p['iterations']! as int,
        parallelism: p['parallelism']! as int,
      );
      if (!params.meetsFloor) {
        throw const FormatException('KDF costs below the floor');
      }
      return KeyEnvelope._(
        keyId: keyId,
        createdAt: createdAt,
        revision: revision,
        params: params,
        passphrase: _readSlot(p),
        recovery: _readSlot(r),
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('not a key envelope: $error');
    }
  }

  /// `(keyId, revision)` from `keys-<keyId>-<revision>.json.gz`.
  static (KeyId, int)? parseFileName(String name) {
    final match = RegExp(r'^keys-([A-Za-z0-9_-]{22})-(\d+)\.json\.gz$')
        .firstMatch(name);
    if (match == null) return null;
    try {
      return (KeyId.fromText(match[1]!), int.parse(match[2]!));
    } on FormatException {
      return null;
    }
  }

  final KeyId keyId;

  /// Hybrid-clock stamp of the key's creation. Never changes; the key
  /// with the latest one is the current key.
  final int createdAt;

  /// The stamp in the file name: a new one each time the envelope is
  /// written.
  final int revision;

  final Argon2Params params;
  final _Wrapped _passphrase;
  final _Wrapped _recovery;

  String get fileName => 'keys-${keyId.text}-$revision.json.gz';

  /// Throws [WrongSecret].
  Future<DataKey> unlock(Secret secret, Kdf kdf) async {
    final (slot, wrapping) = switch (secret) {
      Passphrase() => (
        _passphrase,
        await kdf.argon2id(secret.bytes, _passphrase.salt, params),
      ),
      RecoveryCode() => (
        _recovery,
        recoveryKey(kdf, secret, _recovery.salt, keyId),
      ),
    };
    final kind = secret is Passphrase ? _Slot.passphrase : _Slot.recovery;
    final bytes = unwrapKey(
      slot.wrapped,
      wrapping,
      slot.nonce,
      _aad(keyId, kind),
    );
    if (bytes == null || bytes.length != DataKey.length) {
      throw const WrongSecret();
    }
    return DataKey(keyId, bytes);
  }

  /// Same key, new passphrase slot. [key] must be this envelope's key.
  Future<KeyEnvelope> withPassphrase(
    DataKey key,
    Passphrase passphrase, {
    required int revision,
    required Kdf kdf,
  }) async {
    _checkKey(key);
    if (!passphrase.isStrong) {
      throw WeakPassphrase(Passphrase.check(passphrase.text)!);
    }
    return KeyEnvelope._(
      keyId: keyId,
      createdAt: createdAt,
      revision: revision,
      params: Argon2Params.standard,
      passphrase: await _wrapByPassphrase(
        kdf,
        key,
        passphrase,
        Argon2Params.standard,
      ),
      recovery: _recovery,
    );
  }

  /// Same key, new recovery slot, and the new code to show once.
  Future<(KeyEnvelope, RecoveryCode)> withNewRecoveryCode(
    DataKey key, {
    required int revision,
    required Kdf kdf,
  }) async {
    _checkKey(key);
    final code = RecoveryCode.generate();
    return (
      KeyEnvelope._(
        keyId: keyId,
        createdAt: createdAt,
        revision: revision,
        params: params,
        passphrase: _passphrase,
        recovery: _wrapByCode(kdf, key, code),
      ),
      code,
    );
  }

  Map<String, Object?> toJson() => {
    'format': format,
    'keyId': keyId.text,
    'createdAt': createdAt,
    'passphrase': {
      'kdf': 'argon2id',
      'memoryKiB': params.memoryKiB,
      'iterations': params.iterations,
      'parallelism': params.parallelism,
      ..._slotJson(_passphrase),
    },
    'recovery': {'kdf': 'hkdf-sha256', ..._slotJson(_recovery)},
  };

  void _checkKey(DataKey key) {
    if (key.id != keyId) throw ArgumentError('not the key of this envelope');
  }

  static Future<_Wrapped> _wrapByPassphrase(
    Kdf kdf,
    DataKey key,
    Passphrase passphrase,
    Argon2Params params,
  ) async {
    final salt = randomBytes(16);
    final nonce = randomBytes(12);
    final wrapping = await kdf.argon2id(passphrase.bytes, salt, params);
    return _Wrapped(
      salt,
      nonce,
      wrapKey(key.bytes, wrapping, nonce, _aad(key.id, _Slot.passphrase)),
    );
  }

  static _Wrapped _wrapByCode(Kdf kdf, DataKey key, RecoveryCode code) {
    final salt = randomBytes(16);
    final nonce = randomBytes(12);
    final wrapping = recoveryKey(kdf, code, salt, key.id);
    return _Wrapped(
      salt,
      nonce,
      wrapKey(key.bytes, wrapping, nonce, _aad(key.id, _Slot.recovery)),
    );
  }

  static List<int> _aad(KeyId id, _Slot slot) =>
      ascii.encode('wit1:key:${id.text}:${slot.name}');

  static Map<String, Object?> _slotJson(_Wrapped slot) => {
    'salt': encodeBase64Url(slot.salt),
    'nonce': encodeBase64Url(slot.nonce),
    'wrapped': encodeBase64Url(slot.wrapped),
  };

  static _Wrapped _readSlot(Map<String, Object?> json) {
    final salt = decodeBase64Url(json['salt']! as String);
    final nonce = decodeBase64Url(json['nonce']! as String);
    final wrapped = decodeBase64Url(json['wrapped']! as String);
    if (salt.length != 16 || nonce.length != 12 || wrapped.length != 48) {
      throw const FormatException('wrong slot lengths');
    }
    return _Wrapped(salt, nonce, wrapped);
  }
}
