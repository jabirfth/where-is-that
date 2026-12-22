# Quickstart: Add and Find Items

## Automatic checks (from `app/`)

Flutter is in `C:\dev\worktools\flutter\bin`.

```sh
flutter pub get
dart run build_runner build
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
flutter test
dart run tool/check_licenses.dart
flutter build apk --release
```

Expected: all pass. `flutter test` covers every acceptance scenario that does not need the real camera, including the tap counts and the 1,000-item search time.

Check the built APK: no `CAMERA`, `READ_MEDIA_IMAGES` or `READ_EXTERNAL_STORAGE` permission, `allowBackup` false, version code 2.

## On the phone (owner)

Uninstall any build from increment 0 once. Install the release APK signed with the permanent key.

| # | Check | Expected |
|---|---|---|
| 1 | Airplane mode on for every check below | everything works |
| 2 | Add, shutter, confirm | item screen with the photo within 2 s, no keyboard; 3 taps |
| 3 | Add, then cancel the camera | home again, nothing recorded |
| 4 | Gallery, pick a photo | item recorded; the photo is still in the gallery, unchanged |
| 5 | First item: place row | "No place" |
| 6 | Tap the place, type "Garage shelf", confirm; add another item | the new item is in "Garage shelf" |
| 7 | Type "garage SHELF" in the place sheet | the existing place is offered, no "Create" row |
| 8 | Name an item "Décorations de Noël", go back, search "decor" | found |
| 9 | Search "garage" | all items in "Garage shelf" |
| 10 | Search "xyz" | "Nothing found" |
| 11 | Home, item, place, another place | moved in 3 taps |
| 12 | Delete, Undo | the item is back with photo, name and place |
| 13 | Delete, wait, restart the app | the item is gone |
| 14 | Take a photo and close the app from the recent apps list right after confirming | the item is there after reopening |
| 15 | Record 10 real items with a timer | under 2 minutes |
| 16 | Largest text size and dark theme; TalkBack on home, item and place sheet | usable, everything read aloud |
| 17 | Record 50 items, restart the phone, install the next CI build over this one | all 50 items with photos, names and places |
