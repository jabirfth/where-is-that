import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../places/place_sheet.dart';

/// Shown instead of a screen's header while items are selected: the count,
/// and buttons to close the selection, move or delete the items.
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.count,
    required this.onClose,
    required this.onMove,
    required this.onDelete,
  });

  final int count;
  final VoidCallback onClose;
  final VoidCallback onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: onClose,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.selectedCount(count),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.drive_file_move_outlined),
            tooltip: l10n.moveItems,
            onPressed: onMove,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: l10n.deleteItem,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// Moves or deletes several items with one undo message; shared by the
/// screens that list items.
class GroupActions {
  GroupActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  /// Lets the owner pick a place, then moves [ids] there. Returns false
  /// when the sheet was closed without a choice.
  Future<bool> move(Set<String> ids) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final items = ref.read(itemRepositoryProvider);
    final place = await showPlaceSheet(context);
    if (place == null) return false;
    final move = await items.moveMany(ids, place.id);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.itemsMoved(ids.length)),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () => items.undoMoveMany(move),
        ),
      ),
    );
    return true;
  }

  /// Deletes [ids] at once with undo; the photos are removed when the
  /// message closes without undo.
  Future<void> delete(Set<String> ids) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final items = ref.read(itemRepositoryProvider);
    await items.deleteMany(ids);
    messenger.hideCurrentSnackBar();
    final closed = messenger
        .showSnackBar(
          SnackBar(
            content: Text(l10n.itemsDeleted(ids.length)),
            duration: const Duration(seconds: 5),
            persist: false,
            action: SnackBarAction(
              label: l10n.undo,
              onPressed: () => items.undoDeleteMany(ids),
            ),
          ),
        )
        .closed;
    if (await closed != SnackBarClosedReason.action) {
      for (final id in ids) {
        await items.finishDelete(id);
      }
    }
  }
}
