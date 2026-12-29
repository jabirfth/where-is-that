import 'package:material_ui/material_ui.dart';

import '../../crypto/key_envelope.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/cloud_store.dart';
import '../../sync/encryption.dart';
import 'passphrase_screen.dart';
import 'recovery_code_screen.dart';
import 'secret_screen.dart';

/// Current passphrase or code, then the new passphrase twice (User Story
/// 4). Returns true once the passphrase changed.
Future<bool> changePassphrase(
  BuildContext context,
  Encryption encryption,
) async {
  final l10n = AppLocalizations.of(context);
  var changed = false;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SecretScreen(
        title: l10n.currentSecretTitle,
        intro: l10n.currentSecretIntro,
        fieldLabel: l10n.unlockField,
        buttonLabel: l10n.passphraseNext,
        onSubmit: (context, text) async {
          final current = Secret.parse(text);
          final outcome = await Navigator.of(context).push<String>(
            MaterialPageRoute(
              builder: (_) => PassphraseScreen(
                title: l10n.passphraseNewTitle,
                onChosen: (context, passphrase) async {
                  String result;
                  try {
                    await _either(
                      current,
                      text,
                      (secret) =>
                          encryption.changePassphrase(secret, passphrase),
                    );
                    result = 'done';
                  } on WrongSecret {
                    result = l10n.unlockWrong;
                  } on CloudFailure {
                    result = l10n.unlockOffline;
                  }
                  if (context.mounted) Navigator.of(context).pop(result);
                },
              ),
            ),
          );
          if (outcome != 'done') return outcome ?? '';
          changed = true;
          return null;
        },
      ),
    ),
  );
  if (changed && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.passphraseChanged)));
  }
  return changed;
}

/// The passphrase, then the new code shown once (User Story 4).
Future<void> newRecoveryCode(
  BuildContext context,
  Encryption encryption,
) async {
  final l10n = AppLocalizations.of(context);
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SecretScreen(
        title: l10n.currentSecretTitle,
        intro: l10n.currentPassphraseIntro,
        fieldLabel: l10n.passphraseField,
        buttonLabel: l10n.passphraseNext,
        onSubmit: (context, text) async {
          final RecoveryCode code;
          try {
            code = await encryption.newRecoveryCode(text);
          } on WrongSecret {
            return l10n.unlockWrong;
          } on CloudFailure {
            return l10n.unlockOffline;
          }
          if (!context.mounted) return null;
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => RecoveryCodeScreen(
                code: code,
                confirmLabel: l10n.recoveryDone,
                onConfirm: (_) async => true,
              ),
            ),
          );
          return null;
        },
      ),
    ),
  );
}

/// A text that reads as a code may still be a passphrase.
Future<void> _either(
  Secret secret,
  String text,
  Future<void> Function(Secret) run,
) async {
  try {
    await run(secret);
  } on WrongSecret {
    if (secret is Passphrase) rethrow;
    await run(Passphrase(text));
  }
}
