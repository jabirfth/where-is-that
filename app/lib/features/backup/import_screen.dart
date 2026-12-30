import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../backup/export_format.dart';
import '../../backup/exporter.dart' show NotEnoughSpace;
import '../../backup/importer.dart';
import '../../crypto/key_envelope.dart' show WrongSecret;
import '../../crypto/secret.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../settings/photo_backup_section.dart' show formatSize;
import '../settings/settings_screen.dart' show SettingsNote;
import 'export_screen.dart' show countLines, countsBlock;

enum _Stage { reading, locked, summary, running, done, failed }

/// Import (US2, US3, US6): what the picked file holds and when it was made,
/// then, on confirm, all or nothing. Nothing changes before Import.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({required this.file, super.key});

  /// The picked file: a copy in the app's cache.
  final File file;

  static Route<void> route(File file) =>
      MaterialPageRoute(builder: (_) => ImportScreen(file: file));

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  var _stage = _Stage.reading;
  ImportPlan? _plan;
  ImportResult? _result;

  /// What stopped the import, shown in plain words.
  Object? _failure;
  var _wrongPassphrase = false;
  var _done = 0;
  var _total = 1;
  var _applied = false;
  final _passphrase = TextEditingController();
  var _hidden = true;

  /// Kept, so that [dispose] can still discard the picked copy.
  late final Importer _importer = ref.read(importerProvider);

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _passphrase.dispose();
    // Left without importing: the picked copy goes now.
    if (!_applied) _importer.discard(widget.file);
    super.dispose();
  }

  Future<void> _read({Passphrase? passphrase}) async {
    if (_stage != _Stage.reading) {
      setState(() {
        _stage = _Stage.reading;
        _wrongPassphrase = false;
      });
    }
    try {
      final plan = await _importer.read(widget.file, passphrase: passphrase);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _stage = plan.locked ? _Stage.locked : _Stage.summary;
      });
    } on WrongSecret {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.locked;
        _wrongPassphrase = true;
      });
    } on Object catch (error) {
      if (mounted) _fail(error);
    }
  }

  void _fail(Object error) {
    if (error is! NotAnExport &&
        error is! NewerExport &&
        error is! DamagedExport &&
        error is! NotEnoughSpace) {
      debugPrint('Import failed: $error');
    }
    setState(() {
      _stage = _Stage.failed;
      _failure = error;
    });
  }

  static String _message(AppLocalizations l10n, Object? error) =>
      switch (error) {
        NotAnExport() => l10n.importNotAnExport,
        NewerExport() => l10n.importNewer,
        DamagedExport() => l10n.importDamaged,
        NotEnoughSpace(:final needed) => l10n.exportNoSpace(
          formatSize(l10n, needed),
        ),
        _ => l10n.importFailed,
      };

  Future<void> _apply(ImportPlan plan) async {
    setState(() {
      _stage = _Stage.running;
      _applied = true;
    });
    try {
      final result = await _importer.apply(
        plan,
        progress: (done, total) {
          if (mounted) {
            setState(() {
              _done = done;
              _total = total;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _stage = _Stage.done;
      });
    } on Object catch (error) {
      if (mounted) _fail(error);
    }
  }

  void _unlock() {
    final text = _passphrase.text;
    if (text.trim().isEmpty) return;
    _read(passphrase: Passphrase(text));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final plan = _plan;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.importTitle)),
      body: ListView(
        // Each stage opens at its top, where its message is.
        key: ValueKey(_stage),
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (plan != null && _stage != _Stage.failed)
            ListTile(
              leading: const Icon(Icons.event),
              title: Text(
                l10n.importMadeOn(_formatTime(context, plan.header.madeAtTime)),
              ),
            ),
          ...switch (_stage) {
            _Stage.reading => [
              _Live(l10n.importReading),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            _Stage.locked => _locked(l10n),
            _Stage.summary => _summary(l10n, plan!),
            _Stage.running => [
              _Live(l10n.importProgress(_percent)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LinearProgressIndicator(
                  value: _done / _total,
                  semanticsLabel: l10n.importProgress(_percent),
                ),
              ),
            ],
            _Stage.done => [
              _Live(
                _result!.added == 0 && _result!.changed == 0
                    ? l10n.importNothingNew
                    : l10n.importDone(_result!.added, _result!.changed),
              ),
            ],
            _Stage.failed => [
              _Live(_message(l10n, _failure)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton(
                  onPressed: _pickAnother,
                  child: Text(l10n.importPickAnother),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  int get _percent => (100 * _done / _total).floor();

  List<Widget> _locked(AppLocalizations l10n) => [
    SettingsNote(l10n.importProtected, icon: Icons.lock_outline),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextField(
        controller: _passphrase,
        obscureText: _hidden,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: l10n.importPassphraseField,
          suffixIcon: IconButton(
            tooltip: _hidden ? l10n.passphraseShow : l10n.passphraseHide,
            icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
        onSubmitted: (_) => _unlock(),
      ),
    ),
    if (_wrongPassphrase) _Live(l10n.importWrongPassphrase),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: FilledButton(onPressed: _unlock, child: Text(l10n.importUnlock)),
    ),
  ];

  List<Widget> _summary(AppLocalizations l10n, ImportPlan plan) => [
    if (plan.header.isProtected)
      SettingsNote(l10n.importProtected, icon: Icons.lock_outline),
    countsBlock(l10n.importHolds, [
      ...countLines(
        l10n,
        items: plan.items,
        places: plan.places,
        photos: plan.photos,
      ),
      if (plan.photos > 0)
        plan.header.photos == PhotoChoice.compressed
            ? l10n.importPhotosCompressed
            : l10n.importPhotosOriginal,
    ]),
    if (plan.phoneHasData)
      SettingsNote(
        plan.onBoth > 0
            ? l10n.importMergeNote(plan.onBoth)
            : l10n.importAddNote,
      ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: FilledButton.icon(
        onPressed: () => _apply(plan),
        icon: const Icon(Icons.download),
        label: Text(l10n.importButton),
      ),
    ),
  ];

  Future<void> _pickAnother() async {
    final navigator = Navigator.of(context);
    final file = await ref.read(pickFileProvider)();
    if (file == null || !mounted) return;
    await navigator.pushReplacement(ImportScreen.route(file));
  }

  static String _formatTime(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final m = MaterialLocalizations.of(context);
    final day = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(local);
    return '$day, '
        '${m.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
}

/// A status line read by the screen reader when it appears or changes.
class _Live extends StatelessWidget {
  const _Live(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Semantics(liveRegion: true, child: Text(text)),
  );
}
