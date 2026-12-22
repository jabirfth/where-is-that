# Research: Add and Find Items

Versions were resolved with `flutter pub add --dry-run` against Flutter 3.50.3 on 2026-12-21. Licences are from pub.dev; the licence check in CI confirms them on every merge.

## Dependencies added

| Package | Version | Licence | Use |
|---|---|---|---|
| `drift`, `drift_flutter` | 2.36.0, 0.3.1 | MIT | database |
| `sqlite3` | 3.9.3 | MIT (SQLite: public domain) | bundled SQLite, through build hooks |
| `path_provider`, `path` | 2.1.7, 1.9.1 | BSD-3 | app folders, file paths |
| `image_picker` | 1.2.4 | Apache-2.0, BSD-3 | camera and gallery |
| `flutter_image_compress` | 2.5.1 | MIT | thumbnails |
| `flutter_riverpod` | 3.5.0 | MIT | sharing the database and services between screens, replacing them in tests |
| `uuid` | 4.7.0 | MIT | record identifiers |
| `drift_dev`, `build_runner` (dev) | 2.36.0, 2.17.2 | MIT, BSD-3 | database code generation |
| `mocktail` (dev) | 1.0.5 | MIT | test doubles |

`sqlite3_flutter_libs` is no longer needed: `sqlite3` 3.x bundles SQLite through build hooks, and `drift_flutter` only pulls an empty end-of-life release of it.

## Navigation

- **Decision**: Flutter's built-in `Navigator`. `go_router` is not added.
- **Rationale**: two screens and one bottom sheet, no deep links. `go_router` can come with Settings if it helps then.

## Search

- **Decision**: each name is stored twice, as typed and as a *search key*: lower case, accents removed, punctuation turned into spaces, spaces collapsed. A query is cut into words; every word must start a word of the item's name key or its place's name key (`' ' || key LIKE '% word%'`).
- **Rationale**: covers FR-011 exactly. With 1,000 items a scan takes a few milliseconds, far under the 0.5 s goal. The same key gives place uniqueness (FR-009) through a unique index. No triggers to keep in step when places are renamed in increment 2.
- **Alternatives**: SQLite FTS5 with `unicode61 remove_diacritics 2`. It is bundled, but needs a virtual table kept in step with two tables, and its accent removal was not verified on a device. Revisit above 10,000 items.
- **Accent removal**: a small Dart function with its own table (Latin-1 Supplement and Latin Extended-A, plus `œ`, `æ`, `ß`), tested first. No package needed.

## Photos

- **Capture**: `image_picker` with `ImageSource.camera` opens the phone's camera app, which needs no permission while the manifest does not declare `CAMERA`. The build check confirms no plugin adds it.
- **Gallery**: `ImageSource.gallery` uses the Android Photo Picker, which gives the app only the chosen photo and needs no storage permission (FR-006). It is the default on Android 13 and later; `ImagePickerAndroid.useAndroidPhotoPicker = true` makes Android 12 and earlier use it too where available.
- **Copy**: the picker returns a file in the cache folder. The app copies the bytes unchanged (FR-005) to `<support folder>/photos/<photoId>.<ext>` and makes a JPEG thumbnail, shorter side at most 320 px, quality 80, in `<support folder>/thumbs/<photoId>.jpg`.
- **No partial item**: files are written under a temporary name, then renamed; the database row is inserted last. On any error the files are removed and a message is shown. At start-up, files with no database row are removed.
- **App killed while the camera is open**: Android may stop the app during capture. `retrieveLostData()` at start-up returns the photo, and the item is recorded then (edge case "closed right after the photo is confirmed").
- **No camera app**: the camera call fails; the app shows a message and the gallery button still works.

## Delete and undo

- **Decision**: delete sets `deletedAt` on the item, which hides it at once. Undo clears it. When the undo message closes, the photo files are removed and the item's name and place are cleared; the row stays as a marker for sync in increment 3.
- **App closed during the undo time**: at start-up, deleted items whose photo files still exist are finished the same way (spec: undo does not survive closing).

## Last-used place

- **Decision**: each place has `lastUsedAt`, set when an item is recorded in it or moved to it. A new item takes the place with the latest `lastUsedAt`; with no place yet it has none.
- **Rationale**: one rule gives both FR-004 and the "most recently used first" list.

## Keeping data across updates (FR-015)

- **Signing**: until now release files were signed with each machine's debug key, so a file built by CI could not be installed over one built on the PC without uninstalling. A permanent release key is created now. It is kept outside the repository, with a backup by the owner; CI receives it through repository secrets. Pull requests from forks get no secrets and fall back to the debug key, which is fine for a check.
- **Version code**: `pubspec.yaml` goes to `0.2.0+2`. Each released build must raise the number after `+`.
- **Schema**: database schema version 1. `drift_dev` exports the schema into `app/drift_schemas/` so that the migration to version 2 can be tested against it (constitution VI).
- **Folders**: the database and photos live in the app's private support folder, which survives updates and is wiped on uninstall.

## Android backup

- **Finding**: Android Auto Backup is on by default and would copy the database and photos to the owner's Google Drive without asking.
- **Decision**: `android:allowBackup="false"`, plus `dataExtractionRules` that exclude everything from cloud backup. Phone-to-phone transfer stays allowed, since nothing goes to a cloud.
- **Rationale**: constitution III, nothing leaves the phone without consent. Cloud copies come with increment 3, compressed and opt-in.

## Generated code

- **Decision**: drift's generated files (`*.g.dart`) are not committed, like the translation files. CI runs `dart run build_runner build` after `flutter pub get` in every job that compiles. `analysis_options.yaml` excludes them.
- **Rationale**: no stale generated code in reviews.

## Tests

- **Database**: drift `NativeDatabase.memory()` in plain `flutter test`; `sqlite3` builds SQLite for the test machine through its build hook. Risk: if the hook fails on the Windows PC or in CI, tests use a file database in a temporary folder with the system SQLite. Checked in the first setup task.
- **Camera, gallery, thumbnails**: behind small interfaces (`PhotoSource`, `Thumbnailer`), replaced by fakes in tests. The real ones are checked by hand on the phone.
- **Tap budgets**: widget tests count the taps inside the app with a fake camera that returns a photo at once (the shutter and confirm taps are in the camera app, checked by hand).

## Found during implementation

- **SQLite in tests**: the `sqlite3` build hook works on Windows and in CI; no fallback was needed.
- **Widget tests and drift**: drift closes its query streams on a timer, which a widget test reports as pending. The test database uses `closeStreamsSynchronously: true`.
- **Android lint crash**: `image_picker_android` 0.8.13 makes Android lint crash during release builds ("a bug in lint", `NoSuchMethodError` in `JavaDocParser`), locally and in CI. Release builds skip lint (`checkReleaseBuilds = false` in `app/android/app/build.gradle.kts`). The app has no Android code of its own; try turning it back on when the plugin or the Android Gradle plugin is updated.
- **Snack bars with a button** stay on screen until dismissed by default in Flutter 3.50 (`persist`). The undo message sets `persist: false` so that it closes after 5 seconds.
