import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_settings.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/sync_engine.dart';
import '../settings/settings_screen.dart';

/// A small, non-blocking notice on the home screen when sync needs the
/// owner: sign in again, Drive full, or update the app. A tap opens
/// Settings. Having no network needs nothing from the owner: no notice.
class SyncNotice extends ConsumerWidget {
  const SyncNotice({super.key});

  static const _needsOwner = {
    SyncProblem.signInNeeded,
    SyncProblem.driveFull,
    SyncProblem.newerVersion,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(syncEngineProvider);
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: engine.status,
      builder: (context, status, _) {
        final problem = status.problem;
        if (!status.connected || !_needsOwner.contains(problem)) {
          return const SizedBox.shrink();
        }
        final l10n = AppLocalizations.of(context);
        final colors = Theme.of(context).colorScheme;
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          color: colors.errorContainer,
          child: ListTile(
            leading: Icon(Icons.cloud_off, color: colors.onErrorContainer),
            title: Text(
              problemMessage(l10n, problem!),
              style: TextStyle(color: colors.onErrorContainer),
            ),
            trailing: Icon(Icons.chevron_right, color: colors.onErrorContainer),
            onTap: () => Navigator.of(context).push(SettingsScreen.route()),
          ),
        );
      },
    );
  }
}
