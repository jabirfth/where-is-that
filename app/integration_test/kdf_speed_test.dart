import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:whereisthat/crypto/kdf.dart';
import 'package:whereisthat/crypto/key_envelope.dart';

/// Run on a phone (quickstart, automated step 3):
///   flutter test integration_test/kdf_speed_test.dart
///
/// One passphrase check with the standard costs must take 0.5 to 2 s. Over
/// 2 s, switch Argon2id to the native fallback (research.md).
///
/// An emulator runs on the PC's faster processor, so with
/// `--dart-define=EMULATOR=true` only the 2 s limit is checked.
const onEmulator = bool.fromEnvironment('EMULATOR');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('one passphrase check takes 0.5 to 2 s', (tester) async {
    const kdf = StandardKdf();
    final passphrase = Passphrase('a passphrase for timing only');
    final (envelope, key, _) = await tester.runAsync(
      () => KeyEnvelope.create(passphrase, stamp: 1, kdf: kdf),
    ) as (KeyEnvelope, dynamic, dynamic);

    final watch = Stopwatch()..start();
    final opened = await tester.runAsync(
      () => envelope.unlock(passphrase, kdf),
    );
    watch.stop();

    expect(opened!.id, envelope.keyId);
    // ignore: avoid_print
    print('Argon2id unlock: ${watch.elapsedMilliseconds} ms');
    expect(
      watch.elapsedMilliseconds,
      onEmulator ? lessThanOrEqualTo(2000) : inInclusiveRange(500, 2000),
    );
    expect(key, isNotNull);
  });
}
