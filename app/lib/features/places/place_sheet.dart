import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/names.dart';
import '../../data/providers.dart';
import '../../data/search_key.dart';
import '../../l10n/app_localizations.dart';

/// Lets the owner pick a place or create one. Returns the chosen place, or
/// null when the sheet is closed.
Future<Place?> showPlaceSheet(BuildContext context) =>
    showModalBottomSheet<Place>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => const PlaceSheet(),
    );

class PlaceSheet extends ConsumerStatefulWidget {
  const PlaceSheet({super.key});

  @override
  ConsumerState<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends ConsumerState<PlaceSheet> {
  late final Stream<List<Place>> _places;
  final _field = TextEditingController();
  String _typedKey = '';

  @override
  void initState() {
    super.initState();
    _places = ref.read(placeRepositoryProvider).watchPlaces();
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_typedKey.isEmpty) return;
    final place = await ref
        .read(placeRepositoryProvider)
        .findOrCreate(_field.text);
    if (mounted) Navigator.of(context).pop(place);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Keeps the field above the keyboard.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: StreamBuilder<List<Place>>(
        stream: _places,
        builder: (context, snapshot) {
          final all = snapshot.data ?? const <Place>[];
          final shown = _typedKey.isEmpty
              ? all
              : all.where((p) => matchesWords(_typedKey, [p.nameKey])).toList();
          final exists = all.any((p) => p.nameKey == _typedKey);

          return CustomScrollView(
            shrinkWrap: true,
            slivers: [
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
              ),
              if (_typedKey.isNotEmpty && !exists)
                SliverToBoxAdapter(
                  child: ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(l10n.createPlace(_field.text.trim())),
                    onTap: _create,
                  ),
                ),
              SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) => ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(
                    shown[index].name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.of(context).pop(shown[index]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
