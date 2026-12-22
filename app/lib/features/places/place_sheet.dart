import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/names.dart';
import '../../data/place_repository.dart';
import '../../data/place_tree.dart';
import '../../data/providers.dart';
import '../../data/search_key.dart';
import '../../l10n/app_localizations.dart';
import '../common/place_path.dart';

/// What the owner chose in the place sheet: a place, or the top level
/// (only offered when moving a place).
class PlaceChoice {
  const PlaceChoice(this.place);

  /// Null means the top level.
  final Place? place;
}

/// Lets the owner pick a place or create one. Returns the chosen place, or
/// null when the sheet is closed.
Future<Place?> showPlaceSheet(BuildContext context) async =>
    (await showPlaceChoiceSheet(context))?.place;

/// The place sheet with every option: [excludeSubtreeOf] hides a place and
/// everything inside it, [allowTopLevel] offers the top level.
Future<PlaceChoice?> showPlaceChoiceSheet(
  BuildContext context, {
  String? excludeSubtreeOf,
  bool allowTopLevel = false,
}) => showModalBottomSheet<PlaceChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => PlaceSheet(
    excludeSubtreeOf: excludeSubtreeOf,
    allowTopLevel: allowTopLevel,
  ),
);

class PlaceSheet extends ConsumerStatefulWidget {
  const PlaceSheet({
    super.key,
    this.excludeSubtreeOf,
    this.allowTopLevel = false,
  });

  final String? excludeSubtreeOf;
  final bool allowTopLevel;

  @override
  ConsumerState<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends ConsumerState<PlaceSheet> {
  static const _recentCount = 5;

  late final Stream<PlaceTree> _tree;
  late final Stream<List<PlaceView>> _recent;
  final _field = TextEditingController();
  String _typedKey = '';

  /// The place whose inside is shown; null for the top level.
  String? _openId;

  @override
  void initState() {
    super.initState();
    final places = ref.read(placeRepositoryProvider);
    _tree = places.watchTree();
    // A few more than shown, in case some are hidden while moving a place.
    _recent = places.watchRecent(limit: _recentCount * 3);
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  bool _visible(String id, PlaceTree tree) {
    final hidden = widget.excludeSubtreeOf;
    return hidden == null || !tree.contains(hidden, id);
  }

  void _pick(Place? place) => Navigator.of(context).pop(PlaceChoice(place));

  Future<void> _create() async {
    if (_typedKey.isEmpty) return;
    final place = await ref
        .read(placeRepositoryProvider)
        .findOrCreate(_field.text, parentId: _openId);
    if (mounted) _pick(place);
  }

  void _open(String? id) => setState(() => _openId = id);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Keeps the field above the keyboard.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: StreamBuilder<PlaceTree>(
        stream: _tree,
        builder: (context, treeSnapshot) {
          final tree = treeSnapshot.data;
          if (tree == null) return const SizedBox(height: 120);
          // The open place may have been removed meanwhile.
          final open = tree[_openId];
          return StreamBuilder<List<PlaceView>>(
            stream: _recent,
            builder: (context, recentSnapshot) => CustomScrollView(
              shrinkWrap: true,
              slivers: [
                _header(context, l10n),
                if (_typedKey.isNotEmpty)
                  ..._matches(context, l10n, tree, open)
                else ...[
                  if (open == null) ...[
                    if (widget.allowTopLevel)
                      SliverToBoxAdapter(
                        child: ListTile(
                          leading: const Icon(Icons.vertical_align_top),
                          title: Text(l10n.topLevel),
                          onTap: () => _pick(null),
                        ),
                      ),
                    _recentSection(
                      context,
                      l10n,
                      tree,
                      recentSnapshot.data ?? const [],
                    ),
                  ] else
                    _openHeader(context, l10n, tree, open),
                  _allPlaces(context, l10n, tree, open),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, AppLocalizations l10n) =>
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.choosePlace,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _field,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(maxNameLength),
                ],
                decoration: InputDecoration(
                  hintText: l10n.placeFieldHint,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (text) =>
                    setState(() => _typedKey = searchKey(text)),
                onSubmitted: (_) => _create(),
              ),
            ],
          ),
        ),
      );

  /// While typing: a Create row unless the open place already has a place
  /// with that key, then every place whose path matches.
  List<Widget> _matches(
    BuildContext context,
    AppLocalizations l10n,
    PlaceTree tree,
    Place? open,
  ) {
    final exists = tree.children(open?.id).any((p) => p.nameKey == _typedKey);
    final matches = [
      for (final place in tree.places)
        if (_visible(place.id, tree) &&
            matchesWords(_typedKey, tree.pathKeys(place.id)))
          place,
    ]..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    final name = _field.text.trim();
    return [
      if (!exists)
        SliverToBoxAdapter(
          child: ListTile(
            leading: const Icon(Icons.add),
            title: Text(
              open == null
                  ? l10n.createPlace(name)
                  : l10n.createPlaceIn(name, open.name),
            ),
            onTap: _create,
          ),
        ),
      SliverList.builder(
        itemCount: matches.length,
        itemBuilder: (context, index) => ListTile(
          leading: const Icon(Icons.place_outlined),
          title: PlacePath(tree.path(matches[index].id)),
          onTap: () => _pick(matches[index]),
        ),
      ),
    ];
  }

  Widget _recentSection(
    BuildContext context,
    AppLocalizations l10n,
    PlaceTree tree,
    List<PlaceView> recent,
  ) {
    final shown = [
      for (final view in recent)
        if (tree[view.id] != null && _visible(view.id, tree)) view,
    ].take(_recentCount).toList();
    if (shown.isEmpty) return const SliverToBoxAdapter();
    return SliverMainAxisGroup(
      key: const ValueKey('recentPlaces'),
      slivers: [
        _SectionTitle(l10n.recentPlaces),
        SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, index) => ListTile(
            leading: const Icon(Icons.history),
            title: PlacePath(shown[index].path),
            onTap: () => _pick(tree[shown[index].id]),
          ),
        ),
      ],
    );
  }

  /// Inside a place: back to its container, and a row to choose it.
  Widget _openHeader(
    BuildContext context,
    AppLocalizations l10n,
    PlaceTree tree,
    Place open,
  ) => SliverList.list(
    children: [
      ListTile(
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () =>
              _open(tree.chain(open.id).reversed.skip(1).firstOrNull?.id),
        ),
        title: Semantics(
          header: true,
          child: PlacePath(
            tree.path(open.id),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      if (_visible(open.id, tree))
        ListTile(
          leading: const Icon(Icons.check),
          title: Text(l10n.chooseThisPlace(open.name)),
          onTap: () => _pick(open),
        ),
    ],
  );

  /// The places directly inside the open place, or the top-level places.
  Widget _allPlaces(
    BuildContext context,
    AppLocalizations l10n,
    PlaceTree tree,
    Place? open,
  ) {
    final places = [
      for (final place in tree.children(open?.id))
        if (_visible(place.id, tree)) place,
    ];
    return SliverMainAxisGroup(
      key: const ValueKey('allPlaces'),
      slivers: [
        if (open == null && places.isNotEmpty) _SectionTitle(l10n.allPlaces),
        if (open != null && places.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l10n.noPlacesInside),
            ),
          ),
        SliverList.builder(
          itemCount: places.length,
          itemBuilder: (context, index) {
            final place = places[index];
            return ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text(
                place.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _pick(place),
              trailing: IconButton(
                icon: const Icon(Icons.chevron_right),
                tooltip: l10n.openPlace(place.name),
                onPressed: () => _open(place.id),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    ),
  );
}
