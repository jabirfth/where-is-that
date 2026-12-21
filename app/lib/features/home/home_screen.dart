import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/item_repository.dart';
import '../../data/photo_source.dart';
import '../../data/photo_store.dart';
import '../../data/providers.dart';
import '../../l10n/app_localizations.dart';
import '../item/item_screen.dart';
import 'item_tile.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final Stream<List<ItemView>> _recent;

  @override
  void initState() {
    super.initState();
    _recent = ref.read(itemRepositoryProvider).watchRecent();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A title in the page, not a fixed-height bar, so that it can
            // wrap at the largest text sizes.
            Padding(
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
                    onPressed: () => _add(fromCamera: false),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ItemView>>(
                stream: _recent,
                builder: (context, snapshot) {
                  final items = snapshot.data;
                  if (items == null) return const SizedBox.shrink();
                  if (items.isEmpty) return _Message(l10n.homeEmptyMessage);
                  return _ItemList(items);
                },
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(fromCamera: true),
        tooltip: l10n.addButtonTooltip,
        icon: const Icon(Icons.photo_camera_outlined),
        label: Text(l10n.addButton),
      ),
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList(this.items);

  final List<ItemView> items;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      // Room for the Add button over the last row.
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: items.length,
      itemBuilder: (context, index) => ItemTile(
        item: items[index],
        onTap: () =>
            Navigator.of(context).push(ItemScreen.route(items[index].id)),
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
