import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../backup/export_job.dart';
import '../backup/export_screen.dart';
import '../backup/import_screen.dart';
import 'settings_screen.dart';

/// Export and import (specs/007-export-import-release). Shown with or
/// without a cloud account, since neither needs one.
class BackupSection extends ConsumerWidget {
  const BackupSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final job = ref.watch(exportJobProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsHeading(l10n.backupSection),
        StreamBuilder<List<ItemView>>(
          stream: ref.watch(itemRepositoryProvider).watchRecent(),
          builder: (context, items) {
            final hasItems = items.data?.isNotEmpty ?? false;
            return ValueListenableBuilder<ExportJobState>(
              valueListenable: job,
              builder: (context, state, _) => ListTile(
                leading: const Icon(Icons.upload_file),
                title: Text(l10n.exportTitle),
                subtitle: Semantics(
                  liveRegion: state.stage == ExportStage.running,
                  child: Text(switch (state.stage) {
                    ExportStage.running => l10n.exportRunning(state.percent),
                    ExportStage.done => l10n.exportReadyShort,
                    _ when !hasItems => l10n.exportNothing,
                    _ => l10n.exportSubtitle,
                  }),
                ),
                // Shown but not usable without items (US1-5); a running or
                // finished export stays reachable.
                enabled: hasItems || state.stage != ExportStage.idle,
                onTap: () => Navigator.of(context).push(ExportScreen.route()),
              ),
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.download),
          title: Text(l10n.importTitle),
          subtitle: Text(l10n.importSubtitle),
          onTap: () => pickAndImport(context, ref),
        ),
        SettingsNote(l10n.backupNote),
      ],
    );
  }

  /// The system picker, then the import summary: Settings → Import →
  /// [pick] → Import is 2 taps besides picking (SC-005).
  static Future<void> pickAndImport(BuildContext context, WidgetRef ref) async {
    final file = await ref.read(pickFileProvider)();
    if (file == null || !context.mounted) return;
    await Navigator.of(context).push(ImportScreen.route(file));
  }
}
