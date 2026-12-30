import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'data_key.dart';

/// What a sealed file holds; part of the associated data, so a file
/// cannot be read as another kind. `export` seals the entries of an export
/// file (specs/007-export-import-release/data-model.md, "Protection").
enum SealKind { state, photo, off, export }

/// The file was sealed with a key this phone does not hold.
class MissingKey implements Exception {
  const MissingKey(this.keyId);

  final KeyId keyId;

  @override
  String toString() => 'MissingKey(${keyId.text})';
}

/// The sealed bytes fail their check: damaged, altered, truncated, moved
/// to another name, or not sealed at all.
class DamagedSeal implements Exception {
  const DamagedSeal(this.reason);

  final String reason;

  @override
  String toString() => 'DamagedSeal($reason)';
}

/// Seals and opens cloud files (data-model.md, "Sealed file"):
///
/// ```text
/// "WIT1" | keyId (16) | nonce (12) | AES-256-GCM ciphertext | tag (16)
/// ```
abstract final class Seal {
  static final _magic = ascii.encode('WIT1');
  static final _gcm = DartAesGcm.with256bits();

  static const _headerLength = 4 + KeyId.length + 12;
  static const _tagLength = 16;

  /// Bytes a sealed file adds to its plain form.
  static const overhead = _headerLength + _tagLength;

  static bool isSealed(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == _magic[0] &&
      bytes[1] == _magic[1] &&
      bytes[2] == _magic[2] &&
      bytes[3] == _magic[3];

  /// The key a sealed file names; null when the bytes are not sealed or
  /// too short to name one.
  static KeyId? keyIdOf(Uint8List bytes) {
    if (!isSealed(bytes) || bytes.length < 4 + KeyId.length) return null;
    return KeyId(Uint8List.sublistView(bytes, 4, 4 + KeyId.length));
  }

  static Uint8List seal(
    Uint8List plain,
    DataKey key,
    SealKind kind,
    String name,
  ) {
    final nonce = randomBytes(12);
    final box = _gcm.encryptSync(
      plain,
      secretKeyData: SecretKeyData(key.bytes),
      nonce: nonce,
      aad: _aad(kind, name),
    );
    return (BytesBuilder(copy: false)
          ..add(_magic)
          ..add(key.id.bytes)
          ..add(nonce)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .takeBytes();
  }

  /// Throws [MissingKey] when [ring] lacks the key, [DamagedSeal] when the
  /// bytes fail their check.
  static Uint8List open(
    Uint8List sealed,
    KeyRing ring,
    SealKind kind,
    String name,
  ) {
    if (!isSealed(sealed)) throw const DamagedSeal('not sealed');
    if (sealed.length < overhead) throw const DamagedSeal('truncated');
    final keyId = keyIdOf(sealed)!;
    final key = ring.byId(keyId);
    if (key == null) throw MissingKey(keyId);
    final box = SecretBox(
      Uint8List.sublistView(sealed, _headerLength, sealed.length - _tagLength),
      nonce: Uint8List.sublistView(sealed, 4 + KeyId.length, _headerLength),
      mac: Mac(Uint8List.sublistView(sealed, sealed.length - _tagLength)),
    );
    try {
      return Uint8List.fromList(
        _gcm.decryptSync(
          box,
          secretKeyData: SecretKeyData(key.bytes),
          aad: _aad(kind, name),
        ),
      );
    } on SecretBoxAuthenticationError {
      throw const DamagedSeal('tag check failed');
    }
  }

  static List<int> _aad(SealKind kind, String name) =>
      utf8.encode('wit1:${kind.name}:$name');
}

/// AES-256-GCM of a short secret under [wrappingKey]: the 32-byte data key
/// in an envelope slot. Returns ciphertext and tag (48 bytes).
Uint8List wrapKey(
  Uint8List secret,
  Uint8List wrappingKey,
  Uint8List nonce,
  List<int> aad,
) {
  final box = DartAesGcm.with256bits().encryptSync(
    secret,
    secretKeyData: SecretKeyData(wrappingKey),
    nonce: nonce,
    aad: aad,
  );
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

/// Opens [wrapKey]'s output; null when the tag check fails.
Uint8List? unwrapKey(
  Uint8List wrapped,
  Uint8List wrappingKey,
  Uint8List nonce,
  List<int> aad,
) {
  if (wrapped.length < 16) return null;
  try {
    return Uint8List.fromList(
      DartAesGcm.with256bits().decryptSync(
        SecretBox(
          wrapped.sublist(0, wrapped.length - 16),
          nonce: nonce,
          mac: Mac(wrapped.sublist(wrapped.length - 16)),
        ),
        secretKeyData: SecretKeyData(wrappingKey),
        aad: aad,
      ),
    );
  } on SecretBoxAuthenticationError {
    return null;
  }
}
