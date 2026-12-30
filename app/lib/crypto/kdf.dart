import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:hashlib/hashlib.dart' as hashlib;

/// Runs work on another isolate; tests pass a function that runs in place.
typedef KdfApart = Future<R> Function<R>(FutureOr<R> Function() work);

/// Argon2id costs (data-model.md, KeyEnvelope.passphrase.memoryKiB,
/// KeyEnvelope.passphrase.iterations, KeyEnvelope.passphrase.parallelism).
final class Argon2Params {
  const Argon2Params({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// The OWASP baseline, also the floor (research.md).
  static const standard = Argon2Params(
    memoryKiB: 19456,
    iterations: 2,
    parallelism: 1,
  );

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  /// False for costs below [standard]: such an envelope is refused.
  bool get meetsFloor =>
      memoryKiB >= standard.memoryKiB &&
      iterations >= standard.iterations &&
      parallelism >= 1 &&
      parallelism <= 16 &&
      memoryKiB <= 4 * 1024 * 1024 &&
      iterations <= 64;

  @override
  bool operator ==(Object other) =>
      other is Argon2Params &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.parallelism == parallelism;

  @override
  int get hashCode => Object.hash(memoryKiB, iterations, parallelism);
}

/// The key derivations of the envelope, injected so that unit tests run
/// fast and an on-device test measures the real costs.
abstract interface class Kdf {
  /// 32 bytes of Argon2id over [secret]. Slow on purpose: runs off the UI
  /// isolate.
  Future<Uint8List> argon2id(
    List<int> secret,
    List<int> salt,
    Argon2Params params,
  );

  /// 32 bytes of HKDF-SHA256.
  Uint8List hkdf(List<int> ikm, List<int> salt, List<int> info);
}

/// The real derivations, with hashlib.
final class StandardKdf implements Kdf {
  const StandardKdf({this._apart = Isolate.run});

  final KdfApart _apart;

  @override
  Future<Uint8List> argon2id(
    List<int> secret,
    List<int> salt,
    Argon2Params params,
  ) {
    final secretCopy = List<int>.of(secret);
    final saltCopy = List<int>.of(salt);
    final memory = params.memoryKiB;
    final iterations = params.iterations;
    final parallelism = params.parallelism;
    return _apart(
      () => hashlib.Argon2(
        type: hashlib.Argon2Type.argon2id,
        memorySizeKB: memory,
        iterations: iterations,
        parallelism: parallelism,
        hashLength: 32,
        salt: saltCopy,
      ).convert(secretCopy).bytes,
    );
  }

  @override
  Uint8List hkdf(List<int> ikm, List<int> salt, List<int> info) => hashlib
      .sha256
      .hkdf(salt: salt, info: info, keyLength: 32)
      .convert(ikm)
      .bytes;
}
