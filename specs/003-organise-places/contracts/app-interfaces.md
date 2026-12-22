# Interfaces: Organise Places

The app has no external API. These are the boundaries between the screens and the data that the tests rely on, and the screen paths that the tap budgets measure. Signatures not listed are unchanged from [increment 1](../../002-add-and-find-items/contracts/app-interfaces.md).

## Data services (Dart, `app/lib/data/`)

```dart
abstract interface class PlaceRepository {
  Stream<PlaceTree> watchTree();                    // live places; re-emits on any change
  Stream<List<PlaceView>> watchRecent({int limit = 5}); // latest used first, with paths

  /// Same key under the same parent returns the existing place.
  /// Throws ArgumentError when [name] has no letter or digit.
  Future<Place> findOrCreate(String name, {String? parentId});

  /// Throws PlaceNameTaken when a sibling has the same key.
  Future<void> rename(String id, String name);

  /// [parentId] null means top level. Throws PlaceNameTaken, or
  /// ArgumentError when [parentId] is [id] or below it.
  Future<void> move(String id, String? parentId);

  /// Hides the place and moves its places and items up one level.
  Future<PlaceRemoval> remove(String id);
  Future<void> undoRemove(PlaceRemoval removal);
}

abstract interface class ItemRepository {
  // unchanged: record, rename, move, delete, undoDelete, finishDelete, cleanUp
  // record now follows removed places up to a live one (FR-013)
  // move does nothing when the item is already in [placeId]

  Stream<List<ItemView>> watchRecent();             // ItemView.placePath added
  Stream<List<ItemView>> watchSearch(String query); // matches name or any place of the path
  Stream<List<ItemView>> watchInPlace(String placeId); // items directly in it

  Future<GroupMove> moveMany(Set<String> ids, String placeId);
  Future<void> undoMoveMany(GroupMove move);
  Future<void> deleteMany(Set<String> ids);
  Future<void> undoDeleteMany(Set<String> ids);
}

class PlaceTree {
  List<String> path(String? id);        // empty for null
  List<String> pathKeys(String? id);
  List<Place> children(String? id);     // null: top level
  bool contains(String ancestorId, String id);
}

/// PlaceView: id, name, path (List<String>), hasChildren.
/// ItemView: id, name?, placeId?, placePath (List<String>), photoFile, updatedAt.
/// PlaceNameTaken: exception carrying the name and the place that has it.
```

## Widgets with a contract

| Widget | Contract |
|---|---|
| `PlacePath(path, {wrap})` | names joined by the translated separator " › ". Without `wrap`, one line, shortened from the start with "… › " so the last name stays whole; with `wrap`, every name shown. Semantics label: names separated by commas. Empty path: "No place". |
| `showPlaceSheet(context, {excludeSubtreeOf, allowTopLevel})` | returns the chosen `Place`, `PlaceSheetTopLevel` when **Top level** is chosen, or null when closed |
| `ItemList(items, selection)` | tap opens or toggles; touch and hold, or the "Select" screen-reader action, starts selection |

## Screens and tap paths

| Path | Taps | Spec |
|---|---|---|
| Home → item → **place** → recent place | 3 | FR-007, SC-001 |
| Home → item → place → **Open** Garage → type "Shelf 2" → **Create** | 4 + typing | story 1, scenario 1 |
| Home → hold item → 9 × tap item → **Move** → recent place | 12 (budget 14) | FR-011, SC-002 |
| Selection → **Delete** → "10 items deleted · Undo" for 5 s | 1 | FR-011 |
| Home → **Places** → Garage → menu → **Rename** / **Move** / **Remove** | 4 + choice | FR-008 to FR-010, FR-017 |
| Remove → previous level with "Place removed · Undo" for 5 s | 1 | FR-010 |

**Home**: title and **Gallery** in the header; **Places** beside the search field (a third header button did not fit at the largest text size on a small phone). In selection mode the header shows "*n* selected", **Move**, **Delete** and **Close**.

**Item screen**: the place row shows the full path, wrapped, or "No place".

**Places screen**: the title is the place name, with the path of its container above it. It lists child places, then items. The menu holds Rename, Move and Remove. The top level has no menu.

**Place sheet**: field, then *Recent* (up to 5, with paths) and *All places* (top level, or the open place with a back row). "Create *name*" creates inside the open place. When moving a place, **Top level** is offered and the moved subtree is hidden.
