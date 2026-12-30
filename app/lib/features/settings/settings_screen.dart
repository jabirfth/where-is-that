import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_settings.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/sync_engine.dart';
import '../../sync/sync_scheduler.dart';
import 'backup_section.dart';
import 'encryption_section.dart';
import 'photo_backup_section.dart';

/// Settings: the cloud backup, then export and import.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SettingsScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final engine = ref.watch(syncEngineProvider);
    final scheduler = ref.watch(syncSchedulerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ValueListenableBuilder<SyncStatus>(
        valueListenable: engine.status,
        builder: (context, status, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            SettingsHeading(l10n.cloudBackup),
            if (!status.supported)
              SettingsNote(l10n.cloudUnsupported)
            else
              ..._cloudSection(context, engine, scheduler, status, l10n),
            if (status.supported)
              PhotoBackupSection(connected: status.connected),
            if (status.supported)
              EncryptionSection(connected: status.connected),
            // Needs no account: shown on every platform.
            const BackupSection(),
          ],
        ),
      ),
    );
  }

  List<Widget> _cloudSection(
    BuildContext context,
    SyncEngine engine,
    SyncScheduler scheduler,
    SyncStatus status,
    AppLocalizations l10n,
  ) {
    final last = status.lastSyncAt;
    final String? detail = status.syncing
        ? l10n.cloudSyncing
        : last != null
        ? l10n.cloudLastSync(_formatTime(context, last))
        : status.connected
        ? l10n.cloudNeverSynced
        : null;
    final problem = status.connected ? status.problem : null;
    return [
      ListTile(
        leading: Icon(
          status.connected ? Icons.cloud_done_outlined : Icons.cloud_off,
        ),
        title: Text(
          status.connected
              ? l10n.cloudConnectedAs(status.account!)
              : l10n.cloudNotConnected,
        ),
        subtitle: detail == null ? null : Text(detail),
      ),
      if (problem != null) _ProblemCard(problem: problem, engine: engine),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: status.connected
              ? [
                  FilledButton.icon(
                    // Waits out the undo time of a deletion (FR-013).
                    onPressed: status.syncing ? null : scheduler.syncNow,
                    icon: const Icon(Icons.sync),
                    label: Text(l10n.cloudSyncNow),
                  ),
                  OutlinedButton(
                    onPressed: () => _confirmDisconnect(context, engine),
                    child: Text(l10n.cloudDisconnect),
                  ),
                ]
              : [
                  FilledButton.icon(
                    onPressed: engine.connect,
                    icon: const Icon(Icons.add_to_drive),
                    label: Text(l10n.cloudConnect),
                  ),
                ],
        ),
      ),
      SettingsNote(l10n.cloudAccessNote),
      SettingsNote(l10n.cloudDeleteWarning, icon: Icons.warning_amber_outlined),
    ];
  }

  /// States the consequence before it happens (constitution III).
  Future<void> _confirmDisconnect(
    BuildContext context,
    SyncEngine engine,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        // Scrolls at the largest text sizes.
        scrollable: true,
        title: Text(l10n.disconnectTitle),
        content: Text(l10n.disconnectBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.cloudDisconnect),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await engine.disconnect();
  }

  static String _formatTime(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final m = MaterialLocalizations.of(context);
    return '${m.formatMediumDate(local)}, '
        '${m.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
}

/// The plain message of a sync problem, with its action when there is one.
String problemMessage(AppLocalizations l10n, SyncProblem problem) =>
    switch (problem) {
      SyncProblem.offline => l10n.problemOffline,
      SyncProblem.signInNeeded => l10n.problemSignInNeeded,
      SyncProblem.driveFull => l10n.problemDriveFull,
      SyncProblem.damagedFile => l10n.problemDamagedFile,
      SyncProblem.newerVersion => l10n.problemNewerVersion,
      SyncProblem.passphraseNeeded => l10n.problemPassphraseNeeded,
      SyncProblem.unknown => l10n.problemUnknown,
    };

class _ProblemCard extends StatelessWidget {
  const _ProblemCard({required this.problem, required this.engine});

  final SyncProblem problem;
  final SyncEngine engine;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              problemMessage(l10n, problem),
              style: TextStyle(color: colors.onErrorContainer),
            ),
            if (problem == SyncProblem.signInNeeded)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton(
                  onPressed: engine.connect,
                  child: Text(l10n.problemSignIn),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {this.icon = Icons.info_outline, super.key});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );
}
