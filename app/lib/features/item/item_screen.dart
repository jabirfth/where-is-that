import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/names.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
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
          appBar: AppBar(),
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
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: screen.height * 0.5),
            child: ItemPhoto(
              file: photos.photo(item.photoFile),
              fit: BoxFit.contain,
              cacheWidth: (screen.width * pixelRatio).round(),
              semanticLabel: l10n.itemPhoto(item.name ?? l10n.unnamedItem),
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
            title: Text(item.placeName ?? l10n.noPlace),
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
