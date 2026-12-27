import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/photo_source.dart';
import '../../data/photo_store.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../common/item_list.dart';
import '../common/selection_bar.dart';
import '../item/item_screen.dart';
import '../places/places_screen.dart';
import '../settings/settings_screen.dart';
import 'backup_offer.dart';
import 'photo_offer.dart';
import 'sync_notice.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _search = TextEditingController();
  late Stream<List<ItemView>> _items;

  @override
  void initState() {
    super.initState();
    _items = ref.read(itemRepositoryProvider).watchRecent();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    setState(() {
      _items = ref.read(itemRepositoryProvider).watchSearch(query);
    });
  }

  void _clearSearch() {
    _search.clear();
    _onSearchChanged('');
  }

  /// Android may stop the app while the camera is open; the photo the owner
  /// confirmed is then handed over at the next start.
  Future<void> _recoverLostPhoto() async {
    final PickedPhoto? photo;
    try {
      photo = await ref.read(photoSourceProvider).retrieveLost();
    } on Exception {
      return;
    }
    if (photo != null) await _recordAndOpen(photo);
  }

  Future<void> _add({required bool fromCamera}) async {
    final l10n = AppLocalizations.of(context);
    final source = ref.read(photoSourceProvider);
    final PickedPhoto? photo;
    try {
      photo = fromCamera
          ? await source.takePhoto()
          : await source.pickFromGallery();
    } on PhotoSourceUnavailable {
      _showMessage(
        fromCamera ? l10n.cameraUnavailable : l10n.galleryUnavailable,
      );
      return;
    }
    if (photo != null) await _recordAndOpen(photo);
  }

  Future<void> _recordAndOpen(PickedPhoto photo) async {
    final l10n = AppLocalizations.of(context);
    final String id;
    try {
      id = await ref.read(itemRepositoryProvider).record(photo);
    } on RecordFailure {
      _showMessage(l10n.recordFailed);
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(ItemScreen.route(id));
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Ids of the selected items; not empty means selection mode.
  Set<String> _selected = {};

  void _toggle(String id) => setState(() {
    _selected = {..._selected};
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _endSelection() => setState(() => _selected = {});

  /// Only the selected items still listed are acted on (after a search).
  Set<String> _listedSelection(List<ItemView> items) =>
      {for (final item in items) item.id}.intersection(_selected);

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

    return StreamBuilder<List<ItemView>>(
      stream: _items,
      builder: (context, snapshot) {
        final items = snapshot.data;
        final selection = _listedSelection(items ?? const []);
        final selecting = _selected.isNotEmpty;
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _endSelection();
          },
          child: Scaffold(
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (selecting)
                    SelectionBar(
                      count: selection.length,
                      onClose: _endSelection,
                      onMove: () => _moveSelection(selection),
                      onDelete: () => _deleteSelection(selection),
                    )
                  else
                    _Header(onGallery: () => _add(fromCamera: false)),
                  _searchRow(l10n),
                  Expanded(
                    child: items == null
                        ? const SizedBox.shrink()
                        : items.isEmpty
                        ? _Message(
                            _search.text.trim().isEmpty
                                ? l10n.homeEmptyMessage
                                : l10n.nothingFound,
                          )
                        : ItemList(
                            items: items,
                            selected: selection,
                            onToggle: _toggle,
                            // In the list, so that it scrolls away and never
                            // squeezes it at large text sizes.
                            header: selecting || _search.text.trim().isNotEmpty
                                ? null
                                : const Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SyncNotice(),
                                      BackupOffer(),
                                      PhotoDownloadOffer(),
                                    ],
                                  ),
                            // Room for the Add button over the last row.
                            padding: const EdgeInsets.only(bottom: 88),
                          ),
                  ),
                ],
              ),
            ),
            floatingActionButton: selecting
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => _add(fromCamera: true),
                    tooltip: l10n.addButtonTooltip,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(l10n.addButton),
                  ),
          ),
        );
      },
    );
  }

  Widget _searchRow(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _search,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: l10n.searchHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: l10n.clearSearch,
                      onPressed: _clearSearch,
                    ),
              filled: true,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(28)),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.inventory_2_outlined),
          tooltip: l10n.places,
          onPressed: () => Navigator.of(context).push(PlacesScreen.route()),
        ),
        IconButton(
          icon: const Icon(Icons.settings_outlined),
          tooltip: l10n.settings,
          onPressed: () => Navigator.of(context).push(SettingsScreen.route()),
        ),
      ],
    ),
  );
}

/// The app name and the Gallery button.
class _Header extends StatelessWidget {
  const _Header({required this.onGallery});

  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // A title in the page, not a fixed-height bar, so that it can wrap at
    // the largest text sizes.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                l10n.appTitle,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            tooltip: l10n.addFromGallery,
            onPressed: onGallery,
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
