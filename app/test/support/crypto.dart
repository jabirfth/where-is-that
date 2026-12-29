import 'dart:async';
import 'dart:typed_data';

import 'package:hashlib/hashlib.dart' as hashlib;
import 'package:whereisthat/crypto/kdf.dart';

/// Runs work in place, so that tests need no isolate.
Future<R> runInPlaceForTest<R>(FutureOr<R> Function() work) async => work();

/// A fast KDF for unit tests: the HKDF is the real one; Argon2id runs with
/// tiny costs, whatever the envelope asks for. The envelope still records
/// and checks the real parameters, so the floor stays tested.
class FastKdf implements Kdf {
  const FastKdf();

  static const _real = StandardKdf(apart: runInPlaceForTest);

  @override
  Future<Uint8List> argon2id(
    List<int> secret,
    List<int> salt,
    Argon2Params params,
  ) async => hashlib.Argon2(
    type: hashlib.Argon2Type.argon2id,
    iterations: 1,
    memorySizeKB: 8,
    parallelism: 1,
    hashLength: 32,
    salt: salt,
  ).convert(secret).bytes;

  @override
  Uint8List hkdf(List<int> ikm, List<int> salt, List<int> info) =>
      _real.hkdf(ikm, salt, info);
}
