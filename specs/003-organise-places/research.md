# Research: Organise Places

Starting point: the increment 1 code on `main` (schema version 1, `PlaceRepository`, `ItemRepository`, place sheet). No new package is needed.

## Nesting

- **Decision**: each place gets a nullable `parentId` that refers to another place. Null means top-level.
- **Rationale**: the simplest tree. A move or a rename changes one row, so it is instant whatever the number of items (SC-004), and sync in increment 3 merges one field per place.
- **Alternatives**: a stored path per place (`Garage/Shelf 2`) or a closure table. Both must be rewritten for a whole subtree on every rename or move, and they could disagree after a sync merge.

## Paths and search

- **Decision**: paths are computed in Dart from a `PlaceTree` built from all live places (a map from id to place). The item queries still run in SQL (live items joined to their place), and their stream re-runs when either table changes. Each result is then completed with its path from the tree. Search loads the live items, then keeps those where every word of the query starts a word of the item's name key or of any name key in its place's path. This is the `matchesWords` rule already used by the place sheet.
- **Rationale**: FR-006 asks for a match on any place of the path, which a single SQL join on `places` cannot express. A recursive SQL query could, but it needs hand-written SQL outside drift's typed queries, and the same rule would exist twice (SQL for items, Dart for the place sheet). With 1,000 items and a few hundred places, filtering in memory takes a few milliseconds, far under 0.5 s (SC-005). A test measures it with 1,000 items in places nested 5 deep.
- **Alternatives**: a stored `pathKey` column per place, matched with `LIKE`. It is fast at any size but denormalised: every rename or move would have to rewrite the subtree, and sync would have to recompute it. Revisit above 10,000 items, the same threshold as FTS5 in increment 1.
- **Cycles**: the app refuses to move a place into itself or into a place it contains (FR-009). Sync in increment 3 could still produce a cycle, so `PlaceTree` stops at a place it has already visited and treats it as top-level. It never loops.

## Sibling names

- **Decision**: names are unique among the live places that share a container, ignoring capitals, accents and surrounding spaces (FR-003). The repository checks this inside the transaction that creates, renames or moves a place. A conflict on create returns the existing place, as in increment 1. A conflict on rename or move is refused with `PlaceNameTaken`, and the screen says why. The unique index on `nameKey` is replaced by a plain index on `(parentId, nameKey)`.
- **Rationale**: a database constraint cannot be used. Removing a place may leave two siblings with the same name (spec edge case), and a sync merge could do the same. SQLite also treats null `parentId` values as distinct, so a unique index would not protect top-level names.
- **Moving a place into a container that already holds that name**: refused like a rename. The spec only covers renames, but this follows FR-003. The owner can rename first.

## Removing a place

- **Decision**: removing a place sets its `deletedAt` and keeps its row and `parentId`. In the same transaction, its child places and items get the removed place's `parentId` (null for a top-level place), with a new `updatedAt`. The repository returns a `PlaceRemoval` record: the place id, the ids of the moved places and the ids of the moved items. Undo clears `deletedAt` and puts back only those that still point to where they were moved.
- **Rationale**: the row stays as a deletion marker for sync, like finished item deletes. Undo needs no extra table, because it never survives closing the app (spec assumption), so the record is kept in memory by the screen. Nothing is removed for good later: no photo is involved and no start-up clean-up is needed.
- **Items get a new `updatedAt`**, so they move up in the recent items. This is correct ("recorded or changed"), and sync will need it to carry the change. After an undo they keep a new `updatedAt` too: putting back an older time would lose the change in a sync merge.

## Place for new items (FR-013)

- **Decision**: `record` takes the place with the latest `lastUsedAt`, removed places included. While that place is removed, it follows `parentId` up to the first live place. If there is none, the new item has no place.
- **Rationale**: this gives "the place that contained it, or No place" with no new setting. It also stays right after an undo and when several levels are removed one after the other.

## Moving and deleting several items

- **Decision**: `moveMany(ids, placeId)` updates all items in one transaction and returns a `GroupMove` record (item id and previous place id). `undoMoveMany` puts each previous place back. `deleteMany` and `undoDeleteMany` reuse the increment 1 delete rule (`deletedAt`) for several ids, and `finishDelete` runs for each id when the message closes. Start-up clean-up already finishes deletes left over from a closed app.
- **The target becomes the last-used place**, as with a single move (spec story 2, scenario 3).
- **Moving to the current place** (single move): nothing is written and no undo is offered. In a group, items already in the target are left out of the record.

## Selection

- **Decision**: a touch and hold on an item row starts selection mode. Selection is held by the list's screen state (home or place contents) as a set of item ids. The header is replaced by a bar with the count, **Move**, **Delete** and **Close**. Back and Close end the mode. While searching, the actions apply only to selected items that are still listed.
- **Screen readers**: a touch and hold is not easy with TalkBack, so each row also offers a "Select" custom action. Rows read "selected" or "not selected" in selection mode.

## Place sheet and Places screen

- **Place sheet** (choosing a place for an item, or a destination for several items or a place):
  - With the field empty, it shows up to 5 recent places with their paths, then the top-level places. Tapping a row picks it (1 tap, SC-001).
  - Each row with places inside has an **Open** button that shows those places, with a back row and a header path. "Create *name*" then creates the place inside the place that is open (story 1, scenario 1).
  - Typing filters all live places by word start on any name of their path, and offers "Create *name*" unless the place that is open already has a child with that key.
  - To move a place, the sheet hides that place and the places inside it, and adds a **Top level** row.
- **Places screen** (new, FR-017), opened from a **Places** button in the home header: top-level places first. Opening a place shows the places directly inside it, then its items (the item rows from home, with selection), or "This place is empty". Its menu offers **Rename**, **Move** and **Remove**. Remove goes back one level and shows "Place removed · Undo" for 5 seconds.
- **Navigation**: still the built-in `Navigator`. The Places screen is one screen pushed once per level.

## Showing paths

- **Decision**: a `PlacePath` widget shows names joined by " › ". In lists it measures the text, and when it does not fit it drops names from the beginning and starts with "… › ", so the innermost place stays visible (FR-005). The item screen lets the path wrap and shows it whole.
- **Screen readers**: the path is read as its names in order, separated by commas, through a semantics label, so "›" is not read aloud as a symbol.
- **Separator and "…"** are kept in the translation file, so a right-to-left language can change them.

## Database migration (schema 1 to 2)

- **Changes**: `places` gains `parentId` (nullable, refers to `places.id`) and `deletedAt` (nullable). The unique constraint on `nameKey` goes away and an index on `(parentId, nameKey)` is added. SQLite cannot drop a constraint, so drift rebuilds the table (`TableMigration`), copying every row. Existing places become top-level (FR-012). Items are unchanged.
- **Test-first** (constitution VI): `dart run drift_dev make-migrations` exports schema 2 next to schema 1 and generates the schema helpers and a migration test in `app/test/drift/`. This needs `test_dir: test/drift/` in `app/build.yaml`. The test is written and fails before `onUpgrade` exists. It checks that the schema matches and that data survives: places, names, items and photo files from version 1.
- **Foreign keys**: the rebuild runs with `PRAGMA foreign_keys` off, then `PRAGMA foreign_key_check` must return nothing, as drift recommends.

## Version

`pubspec.yaml` goes to `0.3.0+3`. The APK installs over increment 1 builds signed with the permanent key (FR-015, SC-006).
