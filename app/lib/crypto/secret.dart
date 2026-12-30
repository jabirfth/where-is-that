import 'dart:convert';
import 'dart:typed_data';

import 'data_key.dart';

/// What the owner types to open the backup: a passphrase or a recovery
/// code. Neither is ever stored, sent or logged (FR-013).
sealed class Secret {
  const Secret();

  /// A recovery code when [text] reads as one, otherwise a passphrase.
  static Secret parse(String text) => RecoveryCode.looksLikeCode(text)
      ? RecoveryCode.parse(text)
      : Passphrase(text);
}

enum PassphraseProblem { tooShort }

/// A passphrase below the rules was used where a strong one is needed.
class WeakPassphrase implements Exception {
  const WeakPassphrase(this.problem);

  final PassphraseProblem problem;

  @override
  String toString() => 'WeakPassphrase(${problem.name})';
}

/// data-model.md, Passphrase.minLength and Passphrase.bytes.
final class Passphrase extends Secret {
  Passphrase(String text) : text = text.trim();

  /// Throws [WeakPassphrase] when [check] finds a problem.
  factory Passphrase.strong(String text) {
    final problem = check(text);
    if (problem != null) throw WeakPassphrase(problem);
    return Passphrase(text);
  }

  static const minLength = 12;

  /// Null when [text] is strong enough to protect a new key.
  static PassphraseProblem? check(String text) =>
      text.trim().runes.length < minLength ? PassphraseProblem.tooShort : null;

  /// The trimmed text.
  final String text;

  /// The exact UTF-8 bytes, with no case folding or normalisation.
  Uint8List get bytes => utf8.encode(text);

  bool get isStrong => check(text) == null;

  @override
  String toString() => 'Passphrase(…)';
}

/// 128 random bits written as 26 Crockford base32 characters
/// (data-model.md, RecoveryCode.bits, RecoveryCode.alphabet,
/// RecoveryCode.input).
final class RecoveryCode extends Secret {
  RecoveryCode.fromBytes(Uint8List bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != byteLength) {
      throw ArgumentError.value(bytes.length, 'bytes', 'must be $byteLength');
    }
  }

  factory RecoveryCode.generate() =>
      RecoveryCode.fromBytes(randomBytes(byteLength));

  /// Reads a code typed or pasted by the owner. Throws [FormatException].
  factory RecoveryCode.parse(String text) {
    final clean = _normalise(text);
    if (clean.length != characters) {
      throw const FormatException('a recovery code has 26 characters');
    }
    var value = BigInt.zero;
    for (final char in clean.split('')) {
      final digit = _alphabet.indexOf(char);
      if (digit < 0) throw FormatException('not a code character: $char');
      value = (value << 5) | BigInt.from(digit);
    }
    if (value >> (byteLength * 8) != BigInt.zero) {
      throw const FormatException('too large for a recovery code');
    }
    final bytes = Uint8List(byteLength);
    for (var i = byteLength - 1; i >= 0; i--) {
      bytes[i] = (value & BigInt.from(0xFF)).toInt();
      value >>= 8;
    }
    return RecoveryCode.fromBytes(bytes);
  }

  static const byteLength = 16;
  static const characters = 26;
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// True when [text] parses as a code.
  static bool looksLikeCode(String text) {
    try {
      RecoveryCode.parse(text);
      return true;
    } on FormatException {
      return false;
    }
  }

  static String _normalise(String text) => text
      .replaceAll(RegExp(r'[\s-]'), '')
      .toUpperCase()
      .replaceAll('O', '0')
      .replaceAll('I', '1')
      .replaceAll('L', '1');

  final Uint8List bytes;

  /// Groups of 4, joined by dashes, for showing and sharing.
  String get text {
    var value = BigInt.zero;
    for (final byte in bytes) {
      value = (value << 8) | BigInt.from(byte);
    }
    final chars = List.filled(characters, '0');
    for (var i = characters - 1; i >= 0; i--) {
      chars[i] = _alphabet[(value & BigInt.from(31)).toInt()];
      value >>= 5;
    }
    final groups = <String>[
      for (var i = 0; i < characters; i += 4)
        chars.sublist(i, i + 4 > characters ? characters : i + 4).join(),
    ];
    return groups.join('-');
  }

  @override
  String toString() => 'RecoveryCode(…)';
}
