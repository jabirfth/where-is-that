import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../sync/cloud_store.dart';
import '../../sync/encryption.dart';
import 'passphrase_screen.dart';
import 'recovery_code_screen.dart';

/// Passphrase twice, then the recovery code and its tick, then [commit]
/// (User Story 1, and start over in User Story 3). Leaving at any step
/// writes nothing. Returns true once [commit] completed.
Future<bool> chooseNewKey(
  BuildContext context, {
  required Future<PendingKey> Function(String passphrase) prepare,
  required Future<void> Function(PendingKey pending) commit,
}) async {
  final l10n = AppLocalizations.of(context);
  final done = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => PassphraseScreen(
        title: l10n.passphraseChooseTitle,
        onChosen: (context, passphrase) async {
          final pending = await prepare(passphrase);
          if (!context.mounted) return;
          final confirmed = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => RecoveryCodeScreen(
                code: pending.code,
                confirmLabel: l10n.recoveryTurnOn,
                onConfirm: (context) async {
                  try {
                    await commit(pending);
                    return true;
                  } on CloudFailure {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.unlockOffline)),
                      );
                    }
                    return false;
                  }
                },
              ),
            ),
          );
          if ((confirmed ?? false) && context.mounted) {
            Navigator.of(context).pop(true);
          }
        },
      ),
    ),
  );
  return done ?? false;
}
