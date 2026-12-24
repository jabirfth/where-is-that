import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/names.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../common/place_path.dart';
import '../places/place_sheet.dart';
import 'item_photo.dart';

/// One item: its photo, name and place.
class ItemScreen extends ConsumerStatefulWidget {
  const ItemScreen({super.key, required this.itemId});

  final String itemId;

  static Route<void> route(String itemId) =>
      MaterialPageRoute(builder: (context) => ItemScreen(itemId: itemId));

  @override
  ConsumerState<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends ConsumerState<ItemScreen> {
  static const _saveDelay = Duration(milliseconds: 400);

  late final ItemRepository _items;
  late final Stream<ItemView?> _item;
  final _name = TextEditingController();
  bool _nameLoaded = false;
  Timer? _pendingSave;

  @override
  void initState() {
    super.initState();
    _items = ref.read(itemRepositoryProvider);
    _item = _items.watchItem(widget.itemId);
  }

  @override
  void dispose() {
    _saveNameNow();
    _name.dispose();
    super.dispose();
  }

  void _onNameChanged(String _) {
    _pendingSave?.cancel();
    _pendingSave = Timer(_saveDelay, _saveNameNow);
  }

  /// Saves a name change that is still waiting; the repository outlives this
  /// screen, so leaving right after typing keeps the name.
  void _saveNameNow() {
    final pending = _pendingSave;
    if (pending == null) return;
    pending.cancel();
    _pendingSave = null;
    unawaited(_items.rename(widget.itemId, _name.text));
  }

  /// Deletes at once, goes back home and offers undo for a few seconds;
  /// the photo is removed when the message closes without undo.
  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    // The messenger belongs to the app, so the message stays on the home
    // screen after this one closes.
    final messenger = ScaffoldMessenger.of(context);
    final items = _items;
    final id = widget.itemId;
    _saveNameNow();
    await items.delete(id);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.hideCurrentSnackBar();
    final closed = messenger
        .showSnackBar(
          SnackBar(
            content: Text(l10n.itemDeleted),
            duration: const Duration(seconds: 5),
            // A message with a button would otherwise stay until dismissed.
            persist: false,
            action: SnackBarAction(
              label: l10n.undo,
              onPressed: () => items.undoDelete(id),
            ),
          ),
        )
        .closed;
    if (await closed != SnackBarClosedReason.action) {
      await items.finishDelete(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return StreamBuilder<ItemView?>(
      stream: _item,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item != null && !_nameLoaded) {
          _name.text = item.name ?? '';
          _nameLoaded = true;
        }
        return Scaffold(
          appBar: AppBar(
            actions: [
              if (item != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l10n.deleteItem,
                  onPressed: _delete,
                ),
            ],
          ),
          body: item == null
              ? const SizedBox.shrink()
              : _ItemDetails(
                  item: item,
                  name: _name,
                  onNameChanged: _onNameChanged,
                  l10n: l10n,
                ),
        );
      },
    );
  }
}

class _ItemDetails extends ConsumerWidget {
  const _ItemDetails({
    required this.item,
    required this.name,
    required this.onNameChanged,
    required this.l10n,
  });

  final ItemView item;
  final TextEditingController name;
  final ValueChanged<String> onNameChanged;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = ref.watch(photoStoreProvider);
    final screen = MediaQuery.sizeOf(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // A fixed height: the screen does not jump when the photo loads.
          SizedBox(
            height: screen.height * 0.45,
            child: ItemPhoto(
              file: switch (item.photoFile) {
                final f? => photos.photo(f),
                null => null,
              },
              fit: BoxFit.contain,
              cacheWidth: (screen.width * pixelRatio).round(),
              semanticLabel: item.photoFile == null
                  ? l10n.noPhotoOf(item.name ?? l10n.unnamedItem)
                  : l10n.itemPhoto(item.name ?? l10n.unnamedItem),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: name,
              onChanged: onNameChanged,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                LengthLimitingTextInputFormatter(maxNameLength),
              ],
              decoration: InputDecoration(
                labelText: l10n.nameLabel,
                hintText: l10n.unnamedItem,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: PlacePath(item.placePath, wrap: true),
            subtitle: Text(l10n.placeLabel),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final items = ref.read(itemRepositoryProvider);
              final place = await showPlaceSheet(context);
              if (place != null) await items.move(item.id, place.id);
            },
          ),
        ],
      ),
    );
  }
}
