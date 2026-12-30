import 'package:material_ui/material_ui.dart';

import '../../crypto/secret.dart';
import '../../l10n/app_localizations.dart';

/// Asks for a new passphrase twice, with show and hide (FR-016, FR-017).
/// [onChosen] gets the accepted text; it may push the next step.
class PassphraseScreen extends StatefulWidget {
  const PassphraseScreen({
    required this.title,
    required this.onChosen,
    this.intro,
    super.key,
  });

  final String title;

  /// Replaces the usual intro, such as for protecting an export.
  final String? intro;

  /// Called with a strong passphrase typed twice. The screen shows a busy
  /// state until it completes.
  final Future<void> Function(BuildContext context, String passphrase) onChosen;

  @override
  State<PassphraseScreen> createState() => _PassphraseScreenState();
}

class _PassphraseScreenState extends State<PassphraseScreen> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _firstError;
  String? _secondError;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final l10n = AppLocalizations.of(context);
    final tooShort = Passphrase.check(_first.text) != null;
    final differs = !tooShort && _first.text.trim() != _second.text.trim();
    setState(() {
      _firstError = tooShort ? l10n.passphraseTooShort : null;
      _secondError = differs ? l10n.passphraseMismatch : null;
    });
    if (tooShort || differs) return;
    setState(() => _busy = true);
    try {
      await widget.onChosen(context, _first.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _toggle(AppLocalizations l10n) => IconButton(
    tooltip: _hidden ? l10n.passphraseShow : l10n.passphraseHide,
    icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
    onPressed: () => setState(() => _hidden = !_hidden),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.intro ?? l10n.passphraseIntro),
          const SizedBox(height: 16),
          TextField(
            controller: _first,
            obscureText: _hidden,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: l10n.passphraseField,
              errorText: _firstError,
              suffixIcon: _toggle(l10n),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _second,
            obscureText: _hidden,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: l10n.passphraseAgain,
              errorText: _secondError,
              suffixIcon: _toggle(l10n),
            ),
            onSubmitted: (_) => _next(),
          ),
          const SizedBox(height: 24),
          if (_busy)
            Semantics(
              liveRegion: true,
              child: Text(l10n.passphraseWorking, textAlign: TextAlign.center),
            ),
          FilledButton(
            onPressed: _busy ? null : _next,
            child: Text(l10n.passphraseNext),
          ),
        ],
      ),
    );
  }
}
