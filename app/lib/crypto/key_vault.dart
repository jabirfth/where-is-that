import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'data_key.dart';

/// The phone's protected storage for the key ring of each account
/// (data-model.md, KeyRing.keyRing).
abstract interface class KeyVault {
  /// The ring of [account]; empty when there is none or it cannot be read.
  Future<KeyRing> read(String account);

  Future<void> write(String account, KeyRing ring);

  Future<void> clear(String account);
}

/// The ring in the Android Keystore, through flutter_secure_storage.
///
/// Any read failure gives an empty ring: the phone then asks for the
/// passphrase, and the entry is never wiped (research.md, "Key storage on
/// the phone").
class SecureKeyVault implements KeyVault {
  SecureKeyVault({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );

  final FlutterSecureStorage _storage;

  /// `keyRing:<sha-256 of the account address>`: the address itself is
  /// not written.
  static String entryName(String account) =>
      'keyRing:${sha256.convert(utf8.encode(account.trim().toLowerCase()))}';

  @override
  Future<KeyRing> read(String account) async {
    try {
      final text = await _storage.read(key: entryName(account));
      if (text == null) return KeyRing.empty;
      return KeyRing.fromJson(jsonDecode(text) as Map<String, Object?>);
    } on Object {
      return KeyRing.empty;
    }
  }

  @override
  Future<void> write(String account, KeyRing ring) =>
      _storage.write(key: entryName(account), value: jsonEncode(ring.toJson()));

  @override
  Future<void> clear(String account) =>
      _storage.delete(key: entryName(account));
}
