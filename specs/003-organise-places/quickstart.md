# Quickstart: Organise Places

## Automatic checks (from `app/`)

Flutter is in `C:\dev\worktools\flutter\bin`.

```sh
flutter pub get
dart run build_runner build
dart run drift_dev make-migrations   # only after a schema change; must leave no diff
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
flutter test
dart run tool/check_licenses.dart
flutter build apk --release
```

Expected: all pass. `flutter test` covers every acceptance scenario of the [spec](./spec.md), including:

- the migration from schema 1 with real version 1 data;
- the tap counts (move 3, group move of 10 items within 14);
- the 1,000-item search time with places nested 5 deep;
- path shortening at the largest text size;
- screen-reader labels.

Check the built APK: version code 3, and no new permission.

## On the phone (owner)

Start from the increment 1 app with real items. Install the new release APK **over it**, without uninstalling.

| # | Check | Expected |
|---|---|---|
| 1 | After the update | every item has its photo, name and place; former places are top-level |
| 2 | Airplane mode on for every check below | everything works |
| 3 | Item → place → Open "Garage" → type "Shelf 2" → Create; then Open "Shelf 2" → create "Box 3" for another item | paths "Garage › Shelf 2" and "Garage › Shelf 2 › Box 3" on the item screen, recent items and search |
| 4 | Create "Box 1" in "Garage" and in "Attic" | both exist, each with its own path |
| 5 | Search "garage" | items in Garage and in every place inside it |
| 6 | Home → item → place → a recent place | moved in 3 taps; the next new item goes there |
| 7 | Places → Box 3 → Rename "Winter clothes"; search "winter" | new name in every path; items found |
| 8 | Rename a place to the name of a sibling | refused with a message |
| 9 | Move "Shelf 2" into "Cellar" | paths start with "Cellar"; "Shelf 2" and its places are not offered as destinations |
| 10 | Remove "Cellar", then Undo | everything back as before |
| 11 | Remove "Cellar", wait, restart | its places and items are one level up; nothing is lost |
| 12 | Hold an item, select 5 more, Move to a place, then Undo | all go to the place, then each goes back to where it was |
| 13 | Select 3 items, Delete, Undo; then again and wait, restart | back with photos; then gone |
| 14 | Places → a place | its places, then its items; an empty place says so |
| 15 | Nest 6 levels and look at a list | end of the path visible, beginning shortened with "…" |
| 16 | Largest text size, dark theme, TalkBack on home, Places, item screen and place sheet | usable; paths read in order; items can be selected |
| 17 | Reorganise a real box of 10 items into a new nested place, with a timer | under 1 minute |
