import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../common/place_path.dart';
import '../item/item_photo.dart';

/// One item in a list: thumbnail, name and place.
///
/// A touch and hold, or the screen reader's Select action, calls
/// [onToggleSelected]; a selected row is highlighted and ticked.
class ItemTile extends ConsumerWidget {
  const ItemTile({
    super.key,
    required this.item,
    required this.onTap,
    this.onToggleSelected,
    this.selected = false,
  });

  final ItemView item;
  final VoidCallback onTap;
  final VoidCallback? onToggleSelected;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final photos = ref.watch(photoStoreProvider);
    final colors = Theme.of(context).colorScheme;
    final toggle = onToggleSelected;

    return Semantics(
      customSemanticsActions: toggle == null
          ? null
          : {
              CustomSemanticsAction(
                label: selected ? l10n.deselectItem : l10n.selectItem,
              ): toggle,
            },
      child: ListTile(
        onTap: onTap,
        onLongPress: toggle,
        selected: selected,
        selectedTileColor: colors.secondaryContainer,
        selectedColor: colors.onSecondaryContainer,
        leading: SizedBox.square(
          dimension: 56,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ItemPhoto(
                  file: switch (item.photoFile) {
                    final f? => photos.thumbnail(f),
                    null => null,
                  },
                  fit: BoxFit.cover,
                  // The name and place read aloud are enough for this row.
                  semanticLabel: null,
                ),
              ),
              if (selected)
                Align(
                  alignment: Alignment.topLeft,
                  child: Icon(Icons.check_circle, color: colors.primary),
                ),
            ],
          ),
        ),
        title: Text(
          item.name ?? l10n.unnamedItem,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: PlacePath(item.placePath),
      ),
    );
  }
}
