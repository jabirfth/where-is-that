# Data Model: Organise Places

SQLite through drift, **schema version 2**. Everything not listed here is unchanged from [increment 1](../002-add-and-find-items/data-model.md).

## places

| Column | Type | Rule |
|---|---|---|
| `id` | text, primary key | UUID |
| `name` | text | trimmed, 1 to 100 characters |
| `nameKey` | text | search key of `name`; **no longer unique** |
| `parentId` | text, nullable, **new** | refers to `places.id`; null for a top-level place |
| `lastUsedAt` | integer | set on creation and each time an item is recorded in it or moved to it |
| `updatedAt` | integer | last change of the row: rename, move, remove, undo |
| `deletedAt` | integer, nullable, **new** | set by remove; hides the place everywhere |

Index: `places_parent_name` on `(parentId, nameKey)`. The unique index on `nameKey` is dropped.

### Rules

- **Sibling names** (FR-003): no two live places with the same `parentId` may have the same `nameKey`. This is checked in the transaction that creates, renames or moves a place. It is not a database constraint, because a removal may legitimately leave two siblings with the same name (spec edge case).
- **No cycle** (FR-009): a place cannot get as `parentId` itself or any place below it.
- **Live parent**: `parentId` of a live place always names a live place. Removing a place first moves its children up.

### States

```
live --remove--> removed (deletedAt set; children and items moved to its parent) --undo--> live
                     |
                     +--undo time over or app closed--> stays removed (deletion marker for sync)
```

A removed place keeps its `parentId`. New items use it to find the nearest live container (see "Place for new items").

## items

No new column. `placeId` always names a live place or is null. Moving and removing places change only `placeId` and `updatedAt`.

## Migration 1 → 2

1. Rebuild `places` with the new columns and without the unique `nameKey` constraint. Copy every row with `parentId` and `deletedAt` set to null.
2. Create `places_parent_name`.
3. Check that `PRAGMA foreign_key_check` returns nothing.

Every version 1 place becomes a live top-level place with the same id, name and times. Items keep their `placeId` (FR-012, SC-006).

## Derived data (computed, not stored)

### PlaceTree

Built from all live places on each query run.

| Function | Result |
|---|---|
| `path(id)` | names from the top-level place down to `id`, such as `["Garage", "Shelf 2", "Box 3"]` |
| `pathKeys(id)` | the `nameKey` of each of those places |
| `children(id)` | live places whose `parentId` is `id` (null for top level), sorted by `nameKey` |
| `contains(ancestorId, id)` | true when `id` is `ancestorId` or below it |

If the stored data ever has a cycle, `PlaceTree` stops at the first place it has already visited.

### ItemView

`placeName` becomes `placePath`, a list of names that is empty when the item has no place. `placeId` stays.

## Queries

- **Recent**: as before (live items, newest `updatedAt` first, at most 50), with `placePath` added.
- **Search**: the query goes through `searchKey`, then is split into words. An item matches when every word starts a word of its `nameKey` or of one of `pathKeys(placeId)`. Newest `updatedAt` first, no limit.
- **Place contents**: the live child places of a place, then its live items, newest `updatedAt` first.
- **Recent places**: the 5 live places with the latest `lastUsedAt`.
- **Place for new items**: take the place with the latest `lastUsedAt` among all places, removed ones included. While it is removed, go to its `parentId`. If none is left, the item gets no place.

## Undo records (memory only)

| Record | Content | Undo puts back |
|---|---|---|
| `PlaceRemoval` | place id, its `parentId`, moved place ids, moved item ids | `deletedAt` cleared; moved places and items that still point to the parent go back into the place |
| `GroupMove` | item id → previous `placeId` | each item's previous place, if the item is still where it was moved |
| group delete | list of item ids | as `undoDelete` for each |

They are lost when the app closes, as the spec says.
