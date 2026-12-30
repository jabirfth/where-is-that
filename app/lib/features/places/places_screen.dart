import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/names.dart';
import '../../data/place_repository.dart';
import '../../data/place_tree.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../data/item_repository.dart';
import '../common/place_path.dart';
import '../common/selection_bar.dart';
import '../home/item_tile.dart';
import '../item/item_screen.dart';
import 'place_sheet.dart';

/// The places inside a place, or the top-level places when [placeId] is
/// null. An open place can be renamed, moved or removed from its menu.
class PlacesScreen extends ConsumerStatefulWidget {
  const PlacesScreen({super.key, this.placeId});

  final String? placeId;

  static Route<void> route([String? placeId]) =>
      MaterialPageRoute(builder: (context) => PlacesScreen(placeId: placeId));

  @override
  ConsumerState<PlacesScreen> createState() => _PlacesScreenState();
}

enum _Action { rename, move, remove }

class _PlacesScreenState extends ConsumerState<PlacesScreen> {
  late final PlaceRepository _places;
  late final Stream<PlaceTree> _tree;
  late final Stream<List<ItemView>> _items;

  /// Ids of the selected items; not empty means selection mode.
  Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _places = ref.read(placeRepositoryProvider);
    _tree = _places.watchTree();
    final placeId = widget.placeId;
    _items = placeId == null
        ? Stream.value(const [])
        : ref.read(itemRepositoryProvider).watchInPlace(placeId);
  }

  void _showMessage(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _rename(Place place) async {
    final l10n = AppLocalizations.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(initial: place.name),
    );
    if (name == null || !mounted) return;
    try {
      await _places.rename(place.id, name);
    } on PlaceNameTaken catch (taken) {
      _showMessage(l10n.placeNameTaken(taken.existing.name));
    } on ArgumentError {
      // Nothing to search in the new name: the old one stays.
    }
  }

  Future<void> _move(Place place) async {
    final l10n = AppLocalizations.of(context);
    final choice = await showPlaceChoiceSheet(
      context,
      excludeSubtreeOf: place.id,
      allowTopLevel: true,
    );
    if (choice == null || !mounted) return;
    try {
      await _places.move(place.id, choice.place?.id);
    } on PlaceNameTaken catch (taken) {
      _showMessage(l10n.placeNameTaken(taken.existing.name));
    }
  }

  /// Removes at once, goes back one level and offers undo for a few seconds.
  Future<void> _remove(Place place) async {
    final l10n = AppLocalizations.of(context);
    // The messenger belongs to the app, so the message stays on the screen
    // below once this one closes.
    final messenger = ScaffoldMessenger.of(context);
    final places = _places;
    final removal = await places.remove(place.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.placeRemoved),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () => places.undoRemove(removal),
        ),
      ),
    );
  }

  void _toggle(String id) => setState(() {
    _selected = {..._selected};
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _endSelection() => setState(() => _selected = {});

  Future<void> _moveSelection(Set<String> ids) async {
    if (await GroupActions(context, ref).move(ids)) _endSelection();
  }

  Future<void> _deleteSelection(Set<String> ids) async {
    final actions = GroupActions(context, ref);
    _endSelection();
    await actions.delete(ids);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return StreamBuilder<PlaceTree>(
      stream: _tree,
      builder: (context, treeSnapshot) => StreamBuilder<List<ItemView>>(
        stream: _items,
        builder: (context, itemsSnapshot) {
          final tree = treeSnapshot.data;
          final items = itemsSnapshot.data ?? const <ItemView>[];
          final place = tree?[widget.placeId];
          final isTop = widget.placeId == null;
          final selection = {for (final item in items) item.id}
              .intersection(_selected);
          final selecting = _selected.isNotEmpty;
          return PopScope(
            canPop: !selecting,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _endSelection();
            },
            child: Scaffold(
              appBar: selecting
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(kToolbarHeight + 12),
                      child: SafeArea(
                        child: SelectionBar(
                          count: selection.length,
                          onClose: _endSelection,
                          onMove: () => _moveSelection(selection),
                          onDelete: () => _deleteSelection(selection),
                        ),
                      ),
                    )
                  : _appBar(l10n, tree, place, isTop),
              body: tree == null || (!isTop && place == null)
                  ? const SizedBox.shrink()
                  : _Contents(
                      places: tree.children(widget.placeId),
                      items: items,
                      selected: selection,
                      onToggle: _toggle,
                      emptyText: isTop ? l10n.noPlacesYet : l10n.placeEmpty,
                    ),
            ),
          );
        },
      ),
    );
  }

  PreferredSizeWidget _appBar(
    AppLocalizations l10n,
    PlaceTree? tree,
    Place? place,
    bool isTop,
  ) => AppBar(
    title: isTop || place == null
        ? Text(isTop ? l10n.places : '')
        : _PlaceTitle(tree: tree!, place: place),
    actions: [
      if (place != null)
        PopupMenuButton<_Action>(
          tooltip: l10n.placeActions,
          onSelected: (action) => switch (action) {
            _Action.rename => _rename(place),
            _Action.move => _move(place),
            _Action.remove => _remove(place),
          },
          itemBuilder: (context) => [
            PopupMenuItem(value: _Action.rename, child: Text(l10n.renamePlace)),
            PopupMenuItem(value: _Action.move, child: Text(l10n.movePlace)),
            PopupMenuItem(value: _Action.remove, child: Text(l10n.removePlace)),
          ],
        ),
    ],
  );
}

/// The name of the open place, with the path of its container above it.
class _PlaceTitle extends StatelessWidget {
  const _PlaceTitle({required this.tree, required this.place});

  final PlaceTree tree;
  final Place place;

  @override
  Widget build(BuildContext context) {
    final container = tree.path(place.id)..removeLast();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (container.isNotEmpty)
          PlacePath(container, style: Theme.of(context).textTheme.bodySmall),
        Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

/// The places inside, then the items stored directly in the place.
class _Contents extends StatelessWidget {
  const _Contents({
    required this.places,
    required this.items,
    required this.selected,
    required this.onToggle,
    required this.emptyText,
  });

  final List<Place> places;
  final List<ItemView> items;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (places.isEmpty && items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyText,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final selecting = selected.isNotEmpty;
    return ListView(
      children: [
        for (final place in places)
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(
              place.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                Navigator.of(context).push(PlacesScreen.route(place.id)),
          ),
        if (places.isNotEmpty && items.isNotEmpty) const Divider(),
        for (final item in items)
          ItemTile(
            item: item,
            selected: selected.contains(item.id),
            onToggleSelected: () => onToggle(item.id),
            onTap: selecting
                ? () => onToggle(item.id)
                : () => Navigator.of(context).push(ItemScreen.route(item.id)),
          ),
      ],
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _field = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_field.text);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.renamePlaceTitle),
      content: TextField(
        controller: _field,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        inputFormatters: [LengthLimitingTextInputFormatter(maxNameLength)],
        decoration: InputDecoration(labelText: l10n.nameLabel),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}
