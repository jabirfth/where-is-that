import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../backup/export_format.dart';
import '../../backup/exporter.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../encryption/passphrase_screen.dart';
import '../settings/photo_backup_section.dart' show formatSize;
import '../settings/settings_screen.dart' show SettingsHeading, SettingsNote;
import 'export_job.dart';

/// Export (US1, US3): the counts and size first, the photo choice and the
/// protection, then the file, shared or saved. Settings → Export → Make
/// file → Share or Save is 3 taps (SC-005).
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ExportScreen());

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  var _choice = PhotoChoice.compressed;
  Future<ExportPlan>? _plan;

  /// Chosen for this file only; dropped once the export starts.
  String? _passphrase;

  @override
  void initState() {
    super.initState();
    _plan = ref.read(exportJobProvider).plan(_choice);
  }

  void _choose(PhotoChoice? choice) {
    if (choice == null || choice == _choice) return;
    setState(() {
      _choice = choice;
      _plan = ref.read(exportJobProvider).plan(choice);
    });
  }

  Future<void> _protect(bool on) async {
    if (!on) {
      setState(() => _passphrase = null);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final chosen = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PassphraseScreen(
          title: l10n.protectTitle,
          intro: l10n.protectIntro,
          onChosen: (context, passphrase) async =>
              Navigator.of(context).pop(passphrase),
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _passphrase = chosen);
  }

  /// Back to the summary, with fresh counts.
  void _again() {
    final job = ref.read(exportJobProvider)..reset();
    setState(() {
      _plan = job.plan(_choice);
    });
  }

  Future<void> _start(ExportPlan plan) async {
    final passphrase = _passphrase;
    setState(() => _passphrase = null);
    await ref.read(exportJobProvider).start(plan, passphrase: passphrase);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final job = ref.watch(exportJobProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.exportTitle)),
      body: ValueListenableBuilder<ExportJobState>(
        valueListenable: job,
        builder: (context, state, _) => ListView(
          // Each stage opens at its top, where its message is.
          key: ValueKey(state.stage),
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: switch (state.stage) {
            ExportStage.idle => _summary(context, l10n),
            ExportStage.running => _running(context, l10n, job, state),
            ExportStage.done => _done(context, l10n, job, state),
            ExportStage.failed => _failed(context, l10n, job, state),
          },
        ),
      ),
    );
  }

  List<Widget> _summary(BuildContext context, AppLocalizations l10n) => [
    FutureBuilder<ExportPlan>(
      future: _plan,
      builder: (context, snapshot) {
        final plan = snapshot.data;
        if (plan == null) {
          return snapshot.hasError
              ? SettingsNote(l10n.exportFailed, icon: Icons.error_outline)
              : const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan.isEmpty)
              SettingsNote(l10n.exportNothing)
            else ...[
              _Counts(
                heading: l10n.exportHolds,
                lines: [
                  l10n.countItems(plan.items),
                  l10n.countPlaces(plan.places),
                  l10n.countPhotos(plan.photoCount),
                ],
              ),
              if (plan.missingPhotos > 0)
                SettingsNote(l10n.exportMissingPhotos(plan.missingPhotos)),
            ],
            SettingsHeading(l10n.exportPhotoChoice),
            RadioGroup<PhotoChoice>(
              groupValue: _choice,
              onChanged: _choose,
              child: Column(
                children: [
                  RadioListTile<PhotoChoice>(
                    value: PhotoChoice.compressed,
                    title: Text(l10n.exportPhotosCompressed),
                    subtitle: Text(l10n.exportPhotosCompressedNote),
                  ),
                  RadioListTile<PhotoChoice>(
                    value: PhotoChoice.original,
                    title: Text(l10n.exportPhotosOriginal),
                    subtitle: Text(l10n.exportPhotosOriginalNote),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.straighten),
              title: Text(
                l10n.exportSize(formatSize(l10n, plan.estimatedBytes)),
              ),
            ),
            SwitchListTile(
              secondary: Icon(
                _passphrase == null ? Icons.lock_open : Icons.lock,
              ),
              title: Text(l10n.protectSwitch),
              value: _passphrase != null,
              onChanged: _protect,
            ),
            _ProtectionNote(protected: _passphrase != null),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: FilledButton.icon(
                onPressed: plan.isEmpty ? null : () => _start(plan),
                icon: const Icon(Icons.save_alt),
                label: Text(l10n.exportMake),
              ),
            ),
          ],
        );
      },
    ),
  ];

  List<Widget> _running(
    BuildContext context,
    AppLocalizations l10n,
    ExportJob job,
    ExportJobState state,
  ) => [
    Padding(
      padding: const EdgeInsets.all(16),
      child: Semantics(
        liveRegion: true,
        child: Text(l10n.exportProgress(state.percent)),
      ),
    ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LinearProgressIndicator(
        value: state.total == 0 ? null : state.done / state.total,
        semanticsLabel: l10n.exportProgress(state.percent),
      ),
    ),
    SettingsNote(l10n.exportKeepUsing),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: OutlinedButton(onPressed: job.cancel, child: Text(l10n.cancel)),
    ),
  ];

  List<Widget> _done(
    BuildContext context,
    AppLocalizations l10n,
    ExportJob job,
    ExportJobState state,
  ) {
    final file = state.file!;
    return [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          liveRegion: true,
          child: Text(l10n.exportDone(p.basename(file.path))),
        ),
      ),
      // Said again before the file leaves the phone (FR-006).
      _ProtectionNote(protected: state.protected),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => ref.read(shareFileProvider)(file),
              icon: const Icon(Icons.share),
              label: Text(l10n.exportShare),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _save(context, l10n, state),
              icon: const Icon(Icons.save),
              label: Text(l10n.exportSave),
            ),
            TextButton(onPressed: _again, child: Text(l10n.exportAgain)),
          ],
        ),
      ),
    ];
  }

  Future<void> _save(
    BuildContext context,
    AppLocalizations l10n,
    ExportJobState state,
  ) async {
    final file = state.file!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await ref.read(saveFileProvider)(
        p.basename(file.path),
        file.openRead().map(
          (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
        ),
      );
      if (saved) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.exportSaved)));
      }
    } on Object catch (error) {
      debugPrint('Saving the export failed: $error');
      messenger.showSnackBar(SnackBar(content: Text(l10n.exportSaveFailed)));
    }
  }

  List<Widget> _failed(
    BuildContext context,
    AppLocalizations l10n,
    ExportJob job,
    ExportJobState state,
  ) => [
    Padding(
      padding: const EdgeInsets.all(16),
      child: Semantics(
        liveRegion: true,
        child: Text(switch (state.failure) {
          ExportFailure.noSpace => l10n.exportNoSpace(
            formatSize(l10n, state.needed),
          ),
          ExportFailure.cancelled => l10n.exportCancelled,
          _ => l10n.exportFailed,
        }),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: FilledButton(onPressed: _again, child: Text(l10n.exportAgain)),
    ),
  ];
}

/// Whether the file is protected, in plain words (FR-006, US3-3).
class _ProtectionNote extends StatelessWidget {
  const _ProtectionNote({required this.protected});

  final bool protected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return protected
        ? SettingsNote(l10n.protectNote, icon: Icons.lock_outline)
        : SettingsNote(
            l10n.exportUnprotectedWarning,
            icon: Icons.warning_amber_outlined,
          );
  }
}

/// A heading and one line per count, read as one block.
class _Counts extends StatelessWidget {
  const _Counts({required this.heading, required this.lines});

  final String heading;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      leading: const Icon(Icons.inventory_2_outlined),
      title: Text(heading),
      subtitle: Text(lines.join('\n')),
    ),
  );
}

/// The counts of a file, shared with the import screen.
List<String> countLines(
  AppLocalizations l10n, {
  required int items,
  required int places,
  required int photos,
}) => [
  l10n.countItems(items),
  l10n.countPlaces(places),
  l10n.countPhotos(photos),
];

/// The counts block, shared with the import screen.
Widget countsBlock(String heading, List<String> lines) =>
    _Counts(heading: heading, lines: lines);
