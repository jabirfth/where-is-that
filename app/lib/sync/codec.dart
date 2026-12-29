import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

import '../crypto/data_key.dart';
import '../crypto/seal.dart';

/// Bytes ready to leave the phone. Only [Codec] can make one, and
/// `CloudStore.write` accepts nothing else, so no code path can upload
/// uncompressed data (constitution V, FR-006).
final class CompressedBlob {
  CompressedBlob._(this.bytes, this.rawSize, this.hash);

  /// gzip of the canonical JSON.
  final Uint8List bytes;

  /// Size of the canonical JSON before compression, in bytes.
  final int rawSize;

  /// SHA-256 of the canonical JSON, hex: equal data gives an equal hash.
  final String hash;
}

/// What `CloudStore.write` accepts: a [CompressedBlob], plain or sealed
/// (specs/006-cloud-encryption). Compression always comes first, so no
/// path can send uncompressed or plain-while-sealed data by accident.
final class CloudBlob {
  CloudBlob._(this.compressed, this.bytes, this.keyId);

  /// The gzip bytes as they are, as in increment 3.
  factory CloudBlob.plain(CompressedBlob blob) =>
      CloudBlob._(blob, blob.bytes, null);

  /// The gzip bytes sealed with [key] under [name].
  factory CloudBlob.sealed(
    CompressedBlob blob,
    DataKey key,
    String name, {
    SealKind kind = SealKind.state,
  }) => CloudBlob._(blob, Seal.seal(blob.bytes, key, kind, name), key.id);

  final CompressedBlob compressed;

  /// The bytes to store.
  final Uint8List bytes;

  /// The sealing key; null when plain.
  final KeyId? keyId;

  /// The gzip bytes of a stored file, plain or sealed. Throws [MissingKey]
  /// when [ring] lacks the key, [DamagedFile] when a seal fails its check.
  static Uint8List open(
    Uint8List stored,
    KeyRing ring,
    String name, {
    SealKind kind = SealKind.state,
  }) {
    if (!Seal.isSealed(stored)) return stored;
    try {
      return Seal.open(stored, ring, kind, name);
    } on DamagedSeal catch (error) {
      throw DamagedFile(error);
    }
  }
}

/// A cloud file that cannot be read: not gzip, damaged, or not a JSON
/// object.
class DamagedFile implements Exception {
  const DamagedFile(this.reason);

  final Object reason;

  @override
  String toString() => 'DamagedFile($reason)';
}

/// Canonical JSON (keys sorted at every level) compressed with gzip.
/// Sealing, when on, wraps these bytes: see [CloudBlob].
abstract final class Codec {
  static final _gzip = GZipCodec(level: 6);

  static CompressedBlob encode(Map<String, Object?> json) =>
      _compress(_canonical(json));

  /// The hash [encode] would give, without compressing.
  static String hashOf(Map<String, Object?> json) =>
      sha256.convert(utf8.encode(_canonical(json))).toString();

  static Map<String, Object?> decode(Uint8List bytes) {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(_gzip.decode(bytes)));
    } on Object catch (error) {
      // zlib, UTF-8 and JSON errors all mean the same: unreadable.
      throw DamagedFile(error);
    }
    if (value is! Map<String, Object?>) {
      throw const DamagedFile('not a JSON object');
    }
    return value;
  }

  /// gzip of any JSON value, to test that [decode] refuses non-objects.
  @visibleForTesting
  static Uint8List encodeRawForTest(Object? json) =>
      _compress(_canonical(json)).bytes;

  static CompressedBlob _compress(String canonical) {
    final raw = utf8.encode(canonical);
    return CompressedBlob._(
      Uint8List.fromList(_gzip.encode(raw)),
      raw.length,
      sha256.convert(raw).toString(),
    );
  }

  static String _canonical(Object? json) => jsonEncode(_sorted(json));

  static Object? _sorted(Object? value) => switch (value) {
    Map() => {
      for (final key in (value.keys.map((k) => k as String).toList()..sort()))
        key: _sorted(value[key]),
    },
    List() => [for (final element in value) _sorted(element)],
    _ => value,
  };
}
