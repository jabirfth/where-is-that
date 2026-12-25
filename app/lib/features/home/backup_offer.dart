import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/sync_engine.dart';

/// The one-time offer to back up to Google Drive, shown once items exist
/// and until the owner answers it (FR-002). It never blocks the screen.
class BackupOffer extends ConsumerWidget {
  const BackupOffer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(syncEngineProvider);
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: engine.status,
      builder: (context, status, _) {
        if (!status.supported || status.connected || status.offerDismissed) {
          return const SizedBox.shrink();
        }
        final l10n = AppLocalizations.of(context);
        final text = Theme.of(context).textTheme;
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(l10n.offerTitle, style: text.titleMedium),
                ),
                const SizedBox(height: 8),
                Text(l10n.offerBody, style: text.bodyMedium),
                Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: engine.dismissOffer,
                      child: Text(l10n.offerDecline),
                    ),
                    TextButton(
                      onPressed: () => _connect(context, engine),
                      child: Text(l10n.offerAccept),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<void> _connect(BuildContext context, SyncEngine engine) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = AppLocalizations.of(context).backupConnected;
    if (await engine.connect() != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }
}
