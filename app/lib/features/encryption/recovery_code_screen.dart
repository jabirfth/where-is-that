import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../crypto/secret.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';

/// Shows the recovery code once, with the warning, Share, and a tick that
/// must be set before [onConfirm] (FR-016). Pops `true` once it completed.
class RecoveryCodeScreen extends ConsumerStatefulWidget {
  const RecoveryCodeScreen({
    required this.code,
    required this.confirmLabel,
    required this.onConfirm,
    super.key,
  });

  final RecoveryCode code;
  final String confirmLabel;

  /// Writes the change. Returns false to stay on the screen (it reported
  /// why).
  final Future<bool> Function(BuildContext context) onConfirm;

  @override
  ConsumerState<RecoveryCodeScreen> createState() => _RecoveryCodeScreenState();
}

class _RecoveryCodeScreenState extends ConsumerState<RecoveryCodeScreen> {
  bool _saved = false;
  bool _busy = false;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    var done = false;
    try {
      done = await widget.onConfirm(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (done && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final code = widget.code.text;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.recoveryTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            label: l10n.recoveryCodeLabel(code.split('').join(' ')),
            excludeSemantics: true,
            child: SelectableText(
              code,
              key: const Key('recoveryCode'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontFamily: 'monospace', letterSpacing: 1),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Icon(Icons.warning_amber_outlined),
              ),
              Expanded(child: Text(l10n.recoveryWarning)),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.share_outlined),
            label: Text(l10n.recoveryShare),
            onPressed: () => ref.read(shareTextProvider)(code),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _saved,
            title: Text(l10n.recoverySaved),
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: _busy
                ? null
                : (value) => setState(() => _saved = value ?? false),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _saved && !_busy ? _confirm : null,
            child: Text(widget.confirmLabel),
          ),
        ],
      ),
    );
  }
}
