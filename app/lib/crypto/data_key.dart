import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

final _random = Random.secure();

Uint8List randomBytes(int length) =>
    Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

/// base64url without padding.
String encodeBase64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// Reads base64url with or without padding. Throws [FormatException].
Uint8List decodeBase64Url(String text) {
  if (!RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(text)) {
    throw const FormatException('not base64url');
  }
  final padded = text.padRight((text.length + 3) ~/ 4 * 4, '=');
  return base64Url.decode(padded);
}

/// The identity of a data key: 16 random bytes (data-model.md,
/// SealedFile.keyId and KeyEnvelope.keyId).
final class KeyId {
  KeyId(Uint8List bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != length) {
      throw ArgumentError.value(bytes.length, 'bytes', 'must be $length');
    }
  }

  factory KeyId.random() => KeyId(randomBytes(length));

  /// Reads [text]. Throws [FormatException].
  factory KeyId.fromText(String text) {
    final bytes = decodeBase64Url(text);
    if (bytes.length != length || text.length != 22) {
      throw const FormatException('not a key identity');
    }
    return KeyId(bytes);
  }

  static const length = 16;

  final Uint8List bytes;

  /// base64url without padding: 22 characters.
  String get text => encodeBase64Url(bytes);

  @override
  bool operator ==(Object other) =>
      other is KeyId && _equal(other.bytes, bytes);

  @override
  int get hashCode => Object.hashAll(bytes);

  @override
  String toString() => 'KeyId($text)';
}

/// The secret that seals every cloud file of the account: 32 random bytes.
/// It is never written to the cloud in readable form.
final class DataKey {
  DataKey(this.id, Uint8List bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != length) {
      throw ArgumentError.value(bytes.length, 'bytes', 'must be $length');
    }
  }

  factory DataKey.generate() => DataKey(KeyId.random(), randomBytes(length));

  static const length = 32;

  final KeyId id;

  /// The key itself. Only the crypto library reads it.
  final Uint8List bytes;

  @override
  bool operator ==(Object other) =>
      other is DataKey && other.id == id && _equal(other.bytes, bytes);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'DataKey(${id.text})';
}

/// The keys this phone holds for the account; one may be current.
/// Immutable: every change returns a new ring.
final class KeyRing {
  const KeyRing._(this.keys, this._currentId);

  static const empty = KeyRing._([], null);

  /// Reads [toJson]. Throws [FormatException].
  factory KeyRing.fromJson(Map<String, Object?> json) {
    try {
      final keys = [
        for (final entry
            in (json['keys']! as List<Object?>).cast<Map<String, Object?>>())
          DataKey(
            KeyId.fromText(entry['id']! as String),
            decodeBase64Url(entry['key']! as String),
          ),
      ];
      final current = json['current'] as String?;
      final currentId = current == null ? null : KeyId.fromText(current);
      if (currentId != null && !keys.any((k) => k.id == currentId)) {
        throw const FormatException('current key missing');
      }
      return KeyRing._(List.unmodifiable(keys), currentId);
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('not a key ring: $error');
    }
  }

  final List<DataKey> keys;
  final KeyId? _currentId;

  DataKey? get current => _currentId == null ? null : byId(_currentId);

  DataKey? byId(KeyId id) {
    for (final key in keys) {
      if (key.id == id) return key;
    }
    return null;
  }

  /// Adds [key], or keeps the copy already held, and makes it current.
  KeyRing add(DataKey key) => KeyRing._(
    List.unmodifiable([...keys.where((k) => k.id != key.id), key]),
    key.id,
  );

  KeyRing drop(KeyId id) => KeyRing._(
    List.unmodifiable(keys.where((k) => k.id != id)),
    _currentId == id ? null : _currentId,
  );

  KeyRing withoutCurrent() => KeyRing._(keys, null);

  Map<String, Object?> toJson() => {
    'current': _currentId?.text,
    'keys': [
      for (final key in keys)
        {'id': key.id.text, 'key': encodeBase64Url(key.bytes)},
    ],
  };

  @override
  String toString() =>
      'KeyRing(${keys.map((k) => k.id.text).join(', ')}; '
      'current ${_currentId?.text})';
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
