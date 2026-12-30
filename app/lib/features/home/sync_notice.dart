import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_settings.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../encryption/unlock_screen.dart';
import '../settings/photo_backup_section.dart';
import '../settings/settings_screen.dart';

/// A small, non-blocking notice on the home screen when sync needs the
/// owner: sign in again, Drive full, update the app, or enter the
/// passphrase. A tap opens Settings, or the unlock screen. Having no network needs nothing from the owner: no notice.
class SyncNotice extends ConsumerWidget {
  const SyncNotice({super.key});

  static const _needsOwner = {
    SyncProblem.signInNeeded,
    SyncProblem.driveFull,
    SyncProblem.newerVersion,
  };

  /// Photo problems the owner must act on (specs/005-photo-sync).
  static const _photoNeedsOwner = {
    PhotoProblem.signInNeeded,
    PhotoProblem.driveFull,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(syncEngineProvider);
    final photos = ref.watch(photoSyncProvider);
    final encryption = ref.watch(encryptionProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([
        engine.status,
        photos.status,
        encryption.status,
      ]),
      builder: (context, _) {
        final status = engine.current;
        if (!status.connected) return const SizedBox.shrink();
        final l10n = AppLocalizations.of(context);
        final problem = status.problem;
        final photoProblem = photos.status.value.problem;
        final String message;
        var unlock = false;
        if (problem == SyncProblem.passphraseNeeded) {
          unlock = true;
          message = encryption.status.value.restored
              ? l10n.noticePassphrase
              : l10n.noticeEncryptedBackup;
        } else if (_needsOwner.contains(problem)) {
          message = problemMessage(l10n, problem!);
        } else if (_photoNeedsOwner.contains(photoProblem)) {
          message = photoProblemMessage(l10n, photoProblem!);
        } else {
          return const SizedBox.shrink();
        }
        final colors = Theme.of(context).colorScheme;
        // Read out when it appears, wherever the owner is on the screen.
        return Semantics(
          liveRegion: true,
          child: Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            color: colors.errorContainer,
            child: ListTile(
              leading: Icon(
                unlock ? Icons.lock_outline : Icons.cloud_off,
                color: colors.onErrorContainer,
              ),
              title: Text(
                message,
                style: TextStyle(color: colors.onErrorContainer),
              ),
              trailing: Icon(
                Icons.chevron_right,
                color: colors.onErrorContainer,
              ),
              onTap: () => Navigator.of(context)
                  .push(unlock ? UnlockScreen.route() : SettingsScreen.route()),
            ),
          ),
        );
      },
    );
  }
}
