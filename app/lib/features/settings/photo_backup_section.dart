import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_settings.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/photo_sync.dart';
import 'settings_screen.dart';

/// The photo backup part of Settings (specs/005-photo-sync, User Stories 1
/// and 4). Shown under the cloud backup section.
class PhotoBackupSection extends ConsumerStatefulWidget {
  const PhotoBackupSection({required this.connected, super.key});

  /// Cloud backup is connected: photo backup can be switched on.
  final bool connected;

  @override
  ConsumerState<PhotoBackupSection> createState() => _PhotoBackupSectionState();
}

class _PhotoBackupSectionState extends ConsumerState<PhotoBackupSection> {
  bool? _wifiOnly;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final wifiOnly = await LocalSettingsStore(ref.read(databaseProvider))
        .photoWifiOnly();
    if (mounted) setState(() => _wifiOnly = wifiOnly);
    // Up-to-date counts, and photos move while Settings is open.
    if (widget.connected) unawaited(ref.read(photoSyncProvider).run());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shared = ref.watch(sharedSettingsProvider);
    final photos = ref.watch(photoSyncProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsHeading(l10n.photoBackup),
        if (!widget.connected)
          SettingsNote(l10n.photoConnectFirst, icon: Icons.image_outlined)
        else
          StreamBuilder<bool>(
            stream: shared.watchPhotoBackup(),
            builder: (context, snapshot) {
              final on = snapshot.data ?? false;
              return ValueListenableBuilder<PhotoStatus>(
                valueListenable: photos.status,
                builder: (context, status, _) =>
                    _switches(context, l10n, on, status),
              );
            },
          ),
      ],
    );
  }

  Widget _switches(
    BuildContext context,
    AppLocalizations l10n,
    bool on,
    PhotoStatus status,
  ) {
    // With backup off, an accepted download still shows its progress
    // (FR-022).
    final downloading = !on && status.downloading;
    final lines = on
        ? _statusLines(context, l10n, status)
        : downloading
        ? [l10n.photoDownloading, ..._downloadLines(l10n, status)]
        : [l10n.photoOff];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.photo_library_outlined),
          title: Text(l10n.photoBackupSwitch),
          subtitle: Text(lines.join('\n')),
          value: on,
          onChanged: (value) =>
              value ? _confirmOn(context, l10n) : _confirmOff(context, l10n),
        ),
        if (on || downloading)
          SwitchListTile(
            secondary: const Icon(Icons.wifi),
            title: Text(l10n.photoWifiOnly),
            subtitle: Text(l10n.photoWifiOnlyDetail),
            value: _wifiOnly ?? true,
            onChanged: _setWifiOnly,
          ),
      ],
    );
  }

  List<String> _statusLines(
    BuildContext context,
    AppLocalizations l10n,
    PhotoStatus status,
  ) {
    final toSend = status.toSend;
    final toFetch = status.toFetch;
    final bytes = status.cloudBytes;
    return [
      if (status.waitingForWifi)
        l10n.photoWaitingForWifi
      else if (status.problem case final problem?
          when problem != PhotoProblem.waitingForWifi)
        photoProblemMessage(l10n, problem),
      if (toSend == null)
        l10n.photoChecking
      else if (toSend > 0)
        l10n.photoLeftToSend(toSend)
      else if ((toFetch ?? 0) == 0)
        l10n.photoAllBackedUp,
      if (toFetch != null && toFetch > 0) l10n.photoToFetch(toFetch),
      if (bytes != null) l10n.photoSpaceUsed(formatSize(l10n, bytes)),
    ];
  }

  List<String> _downloadLines(AppLocalizations l10n, PhotoStatus status) {
    final toFetch = status.toFetch;
    return [
      if (status.waitingForWifi)
        l10n.photoWaitingForWifi
      else if (status.problem case final problem?
          when problem != PhotoProblem.waitingForWifi)
        photoProblemMessage(l10n, problem),
      if (toFetch != null && toFetch > 0) l10n.photoToFetch(toFetch),
    ];
  }

  Future<void> _setWifiOnly(bool value) async {
    setState(() => _wifiOnly = value);
    await LocalSettingsStore(ref.read(databaseProvider))
        .setPhotoWifiOnly(value);
    unawaited(ref.read(photoSyncProvider).run());
  }

  /// States the space, the compression, that every phone is concerned, and
  /// Wi-Fi only, before anything is sent (FR-002).
  Future<void> _confirmOn(BuildContext context, AppLocalizations l10n) async {
    final photos = ref.read(photoSyncProvider);
    final estimate = photos.estimateBytes();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.photoOnTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<int>(
              future: estimate,
              builder: (context, snapshot) => Text(
                snapshot.hasData
                    ? l10n.photoOnSpace(formatSize(l10n, snapshot.data!))
                    : l10n.photoOnEstimating,
              ),
            ),
            const SizedBox(height: 12),
            Text(l10n.photoOnBody),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.photoOnConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    await ref.read(sharedSettingsProvider).setPhotoBackup(true);
    // The choice reaches Drive at once; photos move after that sync.
    unawaited(ref.read(syncSchedulerProvider).syncNow());
  }

  /// States the consequence before it takes effect (FR-014).
  Future<void> _confirmOff(BuildContext context, AppLocalizations l10n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.photoOffTitle),
        content: Text(l10n.photoOffBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.photoOffConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    ref.read(photoSyncProvider).stop();
    await ref.read(sharedSettingsProvider).setPhotoBackup(false);
    // At once, not after the quiet time: the owner may uninstall next.
    unawaited(ref.read(syncSchedulerProvider).syncNow());
  }
}

String photoProblemMessage(AppLocalizations l10n, PhotoProblem problem) =>
    switch (problem) {
      PhotoProblem.offline => l10n.photoProblemOffline,
      PhotoProblem.waitingForWifi => l10n.photoWaitingForWifi,
      PhotoProblem.signInNeeded => l10n.problemSignInNeeded,
      PhotoProblem.driveFull => l10n.problemDriveFull,
      PhotoProblem.phoneFull => l10n.photoProblemPhoneFull,
      PhotoProblem.damagedPhoto => l10n.photoProblemDamaged,
      PhotoProblem.unknown => l10n.photoProblemUnknown,
    };

/// A size for people: whole megabytes, rounded up, then gigabytes.
String formatSize(AppLocalizations l10n, int bytes) {
  const mb = 1024 * 1024;
  if (bytes < 1024 * mb) {
    return l10n.sizeMegabytes('${(bytes / mb).ceil()}');
  }
  return l10n.sizeGigabytes((bytes / (1024 * mb)).toStringAsFixed(1));
}
