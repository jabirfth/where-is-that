# Data Model: Add and Find Items

SQLite through drift, schema version 1. Identifiers are random UUIDs (text), so records made on two phones never collide once sync arrives. Times are UTC, stored as milliseconds.

## places

| Column | Type | Rule |
|---|---|---|
| `id` | text, primary key | UUID |
| `name` | text | trimmed, 1 to 100 characters |
| `nameKey` | text, unique | search key of `name` (see below) |
| `lastUsedAt` | integer | set on creation and each time an item is recorded in or moved to it |
| `updatedAt` | integer | last change of the row |

- Not deleted in this increment; a place with no item stays (spec edge case).
- Creating a place whose key already exists returns the existing place instead (FR-009).

## items

| Column | Type | Rule |
|---|---|---|
| `id` | text, primary key | UUID |
| `name` | text, nullable | trimmed, at most 100 characters; empty or spaces only is stored as null |
| `nameKey` | text | search key of `name`, empty string when no name |
| `placeId` | text, nullable | refers to `places.id` |
| `photoFile` | text, nullable | file name of the photo copy, `<photoId>.<ext>`; null only after the delete is final |
| `createdAt` | integer | |
| `updatedAt` | integer | creation, name change or move; orders the recent list |
| `deletedAt` | integer, nullable | set by delete; hides the item everywhere |

Indexes: `updatedAt` (recent list), `placeId`.

### States

```
recorded --delete--> deleted (hidden, photo kept) --undo--> recorded
                          |
                          +--undo time over, or next start-up--> finished
                             (photo files removed, name, nameKey, placeId, photoFile cleared)
```

A finished row is kept as a deletion marker for sync in increment 3.

## Photo files

Not a table in this increment: one photo per item. `photoId` is a random UUID; the item keeps the photo file name in `photoFile`.

| File | Content |
|---|---|
| `<support>/photos/<photoId>.<ext>` | the bytes returned by the camera or picker, unchanged; `ext` as received (`jpg`, `heic`, `png`...) |
| `<support>/thumbs/<photoId>.jpg` | JPEG, scaled down so its shorter side is at most 320 px, quality 80 |

`<support>` is the app's private support folder. Files with no matching item are removed at start-up.

## Search key

`searchKey(text)`:

1. lower case;
2. replace accented Latin letters by their base letter (`é`→`e`, `ç`→`c`, `œ`→`oe`, `ß`→`ss`...);
3. replace every character that is not a letter or digit by a space;
4. collapse spaces and trim.

Examples: `"Décorations de Noël"` → `"decorations de noel"`; `"  Attic BOX-3 "` → `"attic box 3"`.

## Queries

- **Recent**: items not deleted, newest `updatedAt` first, at most 50.
- **Search**: the query goes through `searchKey`, then is split into words. An item matches when every word starts a word of its `nameKey` or of its place's `nameKey`. Newest `updatedAt` first, no limit.
- **Last-used place**: the place with the latest `lastUsedAt`, or none.
- **Place list**: all places, latest `lastUsedAt` first; filtered as the owner types with the same word-start rule.
