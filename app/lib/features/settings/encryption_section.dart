import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/cloud_store.dart';
import '../../sync/encryption.dart';
import '../encryption/change_secret_flow.dart' as change;
import '../encryption/new_key_flow.dart';
import '../encryption/unlock_screen.dart';
import 'settings_screen.dart';

/// The encryption part of Settings (specs/006-cloud-encryption). Shown
/// under photo backup when cloud backup is offered.
class EncryptionSection extends ConsumerWidget {
  const EncryptionSection({required this.connected, super.key});

  /// Cloud backup is connected: encryption can be switched on.
  final bool connected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final encryption = ref.watch(encryptionProvider);
    return ValueListenableBuilder<EncryptionStatus>(
      valueListenable: encryption.status,
      builder: (context, status, _) {
        final on = connected && status.on;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsHeading(l10n.encryption),
            if (!connected)
              SettingsNote(
                l10n.encryptionConnectFirst,
                icon: Icons.lock_outline,
              ),
            SwitchListTile(
              secondary: Icon(on ? Icons.lock : Icons.lock_open),
              title: Text(l10n.encryptionSwitch),
              subtitle: connected
                  ? Text(statusLines(l10n, status).join('\n'))
                  : null,
              value: on,
              onChanged: !connected || status.mode == ModeKind.locked
                  ? null
                  : (value) => value
                        ? switchOn(context, ref)
                        : status.mode == ModeKind.sealed
                        ? change.switchOff(context, encryption)
                        : null,
            ),
            if (connected && status.mode == ModeKind.sealed) ...[
              ListTile(
                leading: const Icon(Icons.password),
                title: Text(l10n.encryptionChangePassphrase),
                onTap: () => change.changePassphrase(context, encryption),
              ),
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text(l10n.encryptionNewCode),
                onTap: () => change.newRecoveryCode(context, encryption),
              ),
              SettingsNote(l10n.encryptionRevokeNote),
            ],
            if (connected && status.mode == ModeKind.locked)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonal(
                    onPressed: () =>
                        Navigator.of(context).push(UnlockScreen.route()),
                    child: Text(l10n.encryptionEnterPassphrase),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  static List<String> statusLines(
    AppLocalizations l10n,
    EncryptionStatus status,
  ) {
    if (status.pending) return [l10n.encryptionOnPending];
    final left = status.rewriteLeft;
    return switch (status.mode) {
      null => [l10n.encryptionChecking],
      ModeKind.plain => [
        l10n.encryptionOff,
        if (left > 0) l10n.encryptionDecrypting(left),
      ],
      ModeKind.sealed => [
        l10n.encryptionOnHoldsKey,
        if (left > 0) l10n.encryptionEncrypting(left),
        if (status.photosWaitingForWifi) l10n.encryptionPhotosWaitForWifi,
      ],
      ModeKind.locked => [l10n.encryptionLocked],
    };
  }

  /// Passphrase, then recovery code, then Turn on (User Story 1). Leaving at
  /// any step writes nothing.
  static Future<void> switchOn(BuildContext context, WidgetRef ref) async {
    final encryption = ref.read(encryptionProvider);
    if (encryption.mode == null) {
      try {
        if (await encryption.refresh() is! PlainMode) return;
      } on CloudFailure {
        // Offline: the key waits for the next sync (data-model.md).
      }
      if (!context.mounted) return;
    }
    await chooseNewKey(
      context,
      prepare: encryption.prepare,
      commit: encryption.commit,
    );
  }
}
