import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../item/item_photo.dart';

/// One item in a list: thumbnail, name and place.
class ItemTile extends ConsumerWidget {
  const ItemTile({super.key, required this.item, required this.onTap});

  final ItemView item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final photos = ref.watch(photoStoreProvider);

    return ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox.square(
          dimension: 56,
          child: ItemPhoto(
            file: photos.thumbnail(item.photoFile),
            fit: BoxFit.cover,
            // The name and place read aloud are enough for this row.
            semanticLabel: null,
          ),
        ),
      ),
      title: Text(
        item.name ?? l10n.unnamedItem,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        item.placeName ?? l10n.noPlace,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
