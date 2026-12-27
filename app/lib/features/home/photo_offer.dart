import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_settings.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/photo_sync.dart';
import '../settings/photo_backup_section.dart';

/// The one-time offer, on this phone, to download the photos in Google
/// Drive while photo backup is off (specs/005-photo-sync, FR-022). Built
/// like the backup offer; it never blocks the screen.
class PhotoDownloadOffer extends ConsumerWidget {
  const PhotoDownloadOffer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = ref.watch(photoSyncProvider);
    return ValueListenableBuilder<PhotoStatus>(
      valueListenable: photos.status,
      builder: (context, status, _) {
        final offer = status.offer;
        if (offer == null) return const SizedBox.shrink();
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
                  child: Text(l10n.photoOfferTitle, style: text.titleMedium),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.photoOfferBody(
                    offer.count,
                    formatSize(l10n, offer.bytes),
                  ),
                  style: text.bodyMedium,
                ),
                _WifiNote(style: text.bodyMedium),
                Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: photos.declineOffer,
                      child: Text(l10n.photoOfferDecline),
                    ),
                    TextButton(
                      onPressed: () => unawaited(photos.acceptOffer()),
                      child: Text(l10n.photoOfferAccept),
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
}

/// Says the download waits for Wi-Fi, when this phone's choice says so.
class _WifiNote extends ConsumerStatefulWidget {
  const _WifiNote({this.style});

  final TextStyle? style;

  @override
  ConsumerState<_WifiNote> createState() => _WifiNoteState();
}

class _WifiNoteState extends ConsumerState<_WifiNote> {
  bool _wifiOnly = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final wifiOnly = await LocalSettingsStore(ref.read(databaseProvider))
        .photoWifiOnly();
    if (mounted) setState(() => _wifiOnly = wifiOnly);
  }

  @override
  Widget build(BuildContext context) {
    if (!_wifiOnly) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        AppLocalizations.of(context).photoOfferWifi,
        style: widget.style,
      ),
    );
  }
}
