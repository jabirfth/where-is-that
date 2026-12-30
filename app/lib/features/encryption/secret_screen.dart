import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// One field for a passphrase or a recovery code, with a show toggle
/// (FR-017). [onSubmit] returns the error to show, an empty text to stay
/// silently, or null when done: the screen then pops.
class SecretScreen extends StatefulWidget {
  const SecretScreen({
    required this.title,
    required this.intro,
    required this.fieldLabel,
    required this.buttonLabel,
    required this.onSubmit,
    super.key,
  });

  final String title;
  final String intro;
  final String fieldLabel;
  final String buttonLabel;
  final Future<String?> Function(BuildContext context, String text) onSubmit;

  @override
  State<SecretScreen> createState() => _SecretScreenState();
}

class _SecretScreenState extends State<SecretScreen> {
  final _field = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_field.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await widget.onSubmit(context, _field.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _error = error!.isEmpty ? null : error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.intro),
          const SizedBox(height: 16),
          TextField(
            controller: _field,
            obscureText: _hidden,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: widget.fieldLabel,
              errorText: _error,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _hidden ? l10n.passphraseShow : l10n.passphraseHide,
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 24),
          if (_busy)
            Semantics(
              liveRegion: true,
              child: Text(l10n.unlockChecking, textAlign: TextAlign.center),
            ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(widget.buttonLabel),
          ),
        ],
      ),
    );
  }
}
