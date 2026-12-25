import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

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

/// A cloud file that cannot be read: not gzip, damaged, or not a JSON
/// object.
class DamagedFile implements Exception {
  const DamagedFile(this.reason);

  final Object reason;

  @override
  String toString() => 'DamagedFile($reason)';
}

/// Canonical JSON (keys sorted at every level) compressed with gzip.
/// Encryption, in increment 5, goes after compression in [encode].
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
