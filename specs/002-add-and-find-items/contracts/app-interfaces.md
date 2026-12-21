# Interfaces: Add and Find Items

The app has no external API. These are the boundaries between the screens and the data, which the tests rely on, and the screen paths that the tap budgets measure.

## Data services (Dart, `app/lib/data/`)

```dart
abstract interface class ItemRepository {
  Stream<List<ItemView>> watchRecent();            // at most 50, newest first
  Stream<List<ItemView>> watchSearch(String query); // all matches, newest first
  Stream<ItemView?> watchItem(String id);

  /// Copies the photo, makes its thumbnail, records the item in the
  /// last-used place. Throws RecordFailure and leaves nothing behind on error.
  Future<String> record(PickedPhoto photo);

  Future<void> rename(String id, String? name);    // trims, null when empty
  Future<void> move(String id, String placeId);    // updates place lastUsedAt
  Future<void> delete(String id);                  // hides at once
  Future<void> undoDelete(String id);
  Future<void> finishDelete(String id);            // removes photo files
  Future<void> cleanUp();                          // start-up: finish deletes, remove orphan files
}

abstract interface class PlaceRepository {
  Stream<List<Place>> watchPlaces();               // all, latest used first; the sheet filters by word start
  Future<Place> findOrCreate(String name);         // same key returns the existing place
}

/// ItemView: id, name?, placeName?, thumbnailPath, photoPath, updatedAt.
```

## Platform boundaries (replaced by fakes in tests)

```dart
abstract interface class PhotoSource {
  Future<PickedPhoto?> takePhoto();    // null when cancelled; throws when no camera app
  Future<PickedPhoto?> pickFromGallery();
  Future<PickedPhoto?> retrieveLost(); // Android only; null elsewhere
}

abstract interface class Thumbnailer {
  Future<void> make(String sourcePath, String targetPath); // JPEG, shorter side 320 px, quality 80
}
```

## Screens and tap paths

| Path | Taps | Spec |
|---|---|---|
| Home → **Add** → camera shutter → camera confirm → item screen | 3 (1 in the app) | FR-001, SC-001 |
| Home → **Gallery** → pick photo → item screen | 2 or more, depending on the picker | FR-002 |
| Home → search field → typing → results | 1 + typing | SC-002 |
| Home → item → **place** → existing place | 3 | SC-003 |
| Item → **Delete** → home with "Item deleted · Undo" for 5 s | 1 | FR-013 |

Home has the search field at the top, the recent items or results below, a main **Add** button (camera) and a secondary **Gallery** button. The item screen shows the photo, the name field (no automatic keyboard) and the place row ("No place" when empty). The place sheet has a text field on top and the places below; a "Create *name*" row appears only when no place has the same key.
