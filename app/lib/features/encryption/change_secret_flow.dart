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
          // Refuse a wrong secret here, before the new passphrase is typed.
          final Secret current;
          try {
            current = await _either(
              Secret.parse(text),
              text,
              encryption.checkSecret,
            );
          } on WrongSecret {
            return l10n.unlockWrong;
          } on CloudFailure {
            return l10n.unlockOffline;
          }
          if (!context.mounted) return '';
          final outcome = await Navigator.of(context).push<String>(
            MaterialPageRoute(
              builder: (_) => PassphraseScreen(
                title: l10n.passphraseNewTitle,
                onChosen: (context, passphrase) async {
                  String result;
                  try {
                    await encryption.changePassphrase(current, passphrase);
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

/// A text that reads as a code may still be a passphrase. Returns the
/// secret that [run] accepted.
Future<Secret> _either(
  Secret secret,
  String text,
  Future<void> Function(Secret) run,
) async {
  try {
    await run(secret);
    return secret;
  } on WrongSecret {
    if (secret is Passphrase) rethrow;
    final passphrase = Passphrase(text);
    await run(passphrase);
    return passphrase;
  }
}

/// States the consequence for every phone, then asks for the passphrase or
/// the code before switching encryption off (User Story 5). Returns true
/// once it is off.
Future<bool> switchOff(BuildContext context, Encryption encryption) async {
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(l10n.encryptionOffTitle),
      content: Text(l10n.encryptionOffBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.encryptionOffConfirm),
        ),
      ],
    ),
  );
  if (!(confirmed ?? false) || !context.mounted) return false;
  var done = false;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SecretScreen(
        title: l10n.encryptionOffTitle,
        intro: l10n.currentSecretIntro,
        fieldLabel: l10n.unlockField,
        buttonLabel: l10n.encryptionOffConfirm,
        onSubmit: (context, text) async {
          try {
            await _either(Secret.parse(text), text, encryption.switchOff);
          } on WrongSecret {
            return l10n.unlockWrong;
          } on CloudFailure {
            return l10n.unlockOffline;
          }
          done = true;
          return null;
        },
      ),
    ),
  );
  return done;
}
