import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../home/item_tile.dart';
import '../item/item_screen.dart';

/// A list of items. A tap opens an item, or toggles it while some items
/// are [selected]; a touch and hold starts or changes the selection.
class ItemList extends StatelessWidget {
  const ItemList({
    super.key,
    required this.items,
    required this.selected,
    required this.onToggle,
    this.padding = EdgeInsets.zero,
    this.shrinkWrap = false,
    this.header,
  });

  final List<ItemView> items;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final EdgeInsets padding;
  final bool shrinkWrap;

  /// Shown above the first item, scrolling with the list.
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final selecting = selected.isNotEmpty;
    return ListView.builder(
      padding: padding,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: items.length + (header == null ? 0 : 1),
      itemBuilder: (context, index) {
        final header = this.header;
        if (header != null) {
          if (index == 0) return header;
          index--;
        }
        final item = items[index];
        return ItemTile(
          item: item,
          selected: selected.contains(item.id),
          onToggleSelected: () => onToggle(item.id),
          onTap: selecting
              ? () => onToggle(item.id)
              : () => Navigator.of(context).push(ItemScreen.route(item.id)),
        );
      },
    );
  }
}
