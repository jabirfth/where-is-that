import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../crypto/key_envelope.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../sync/cloud_store.dart';
import 'new_key_flow.dart';

/// Asks a phone without the key for the passphrase or the recovery code,
/// in one field (User Story 2, FR-007). Pops once the backup is open.
class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const UnlockScreen());

  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  final _field = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final l10n = AppLocalizations.of(context);
    final text = _field.text;
    if (text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await _tryEach(text);
    } on WrongSecret {
      error = l10n.unlockWrong;
    } on CloudFailure {
      error = l10n.unlockOffline;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) Navigator.of(context).pop();
  }

  /// A text that reads as a code may still be a passphrase.
  Future<void> _tryEach(String text) async {
    final encryption = ref.read(encryptionProvider);
    final secret = Secret.parse(text);
    try {
      await encryption.unlock(secret);
    } on WrongSecret {
      if (secret is Passphrase) rethrow;
      await encryption.unlock(Passphrase(text));
    }
  }

  /// States that the old copy is lost for good, then makes a new key
  /// (FR-009, User Story 3, scenario 3).
  Future<void> _startOver() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.startOverTitle),
        content: Text(l10n.startOverBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.startOverConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final encryption = ref.read(encryptionProvider);
    final done = await chooseNewKey(
      context,
      prepare: encryption.startOver,
      commit: encryption.commit,
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final restored = ref.watch(encryptionProvider).status.value.restored;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.unlockTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(restored ? l10n.unlockIntro : l10n.unlockIntroNewPhone),
          const SizedBox(height: 16),
          TextField(
            controller: _field,
            obscureText: _hidden,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: l10n.unlockField,
              errorText: _error,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _hidden ? l10n.passphraseShow : l10n.passphraseHide,
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onSubmitted: (_) => _unlock(),
          ),
          const SizedBox(height: 24),
          if (_busy)
            Semantics(
              liveRegion: true,
              child: Text(l10n.unlockChecking, textAlign: TextAlign.center),
            ),
          FilledButton(
            onPressed: _busy ? null : _unlock,
            child: Text(l10n.unlockButton),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : _startOver,
            child: Text(l10n.unlockNeither),
          ),
        ],
      ),
    );
  }
}
