# Tasks: Add and Find Items

**Input**: Design documents from `/specs/002-add-and-find-items/`

**Tests**: required. Constitution VI asks for an automated test per acceptance scenario, or a written manual check ([quickstart.md](./quickstart.md)) when the real camera is involved. In each phase, tests are written first and must fail before the code that makes them pass.

**Format**: `[ID] [P?] [Story] Description`. `[P]` means it can run in parallel with its neighbours (different files, no unfinished dependency).

All paths are relative to the repository root. Run Flutter from `C:\dev\worktools\flutter\bin`.

## Phase 1: Setup

- [X] T001 Add the dependencies and versions from [research.md](./research.md) (Dependencies added) to `app/pubspec.yaml`; set `version: 0.2.0+2`; run `flutter pub get` and `dart run tool/check_licenses.dart`
- [X] T002 [P] Exclude `**/*.g.dart` in `app/analysis_options.yaml` and ignore `*.g.dart` in `app/.gitignore`; add `app/build.yaml` pointing drift's schema export to `app/drift_schemas/`
- [X] T003 [P] Turn off Android backup: `android:allowBackup="false"`, `android:fullBackupContent="false"` and `android:dataExtractionRules="@xml/data_extraction_rules"` in `app/android/app/src/main/AndroidManifest.xml`; create `app/android/app/src/main/res/xml/data_extraction_rules.xml` excluding every domain from cloud backup and allowing device transfer
- [X] T004 [P] Release signing in `app/android/app/build.gradle.kts`: read `app/android/key.properties` when present, otherwise keep the debug key; add `key.properties` and `*.jks` to `app/android/.gitignore`
- [X] T005 Create the permanent keystore outside the repository (`C:\dev\keys\whereisthat-release.jks`) with `keytool`, write `app/android/key.properties`, and confirm `git status` shows neither file
- [X] T006 Update `.github/workflows/ci.yml`: `dart run build_runner build --delete-conflicting-outputs` after `flutter pub get` in the quality (after the format step), test, Android and iOS jobs; in the Android job, write the keystore and `key.properties` from the secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` only when they are set
- [X] T007 **Owner**: back up the keystore and its passwords; approve adding the four secrets to the GitHub repository (then set them with `gh secret set`). Secrets set and keystore backed up, 2026-12-21

## Phase 2: Foundational (blocks every story)

- [X] T008 [P] Write failing tests in `app/test/data/search_key_test.dart` for every rule and example of the search key in [data-model.md](./data-model.md) (Search key)
- [X] T009 Implement `searchKey` in `app/lib/data/search_key.dart` until T008 passes
- [X] T010 Define the tables `places` and `items` in `app/lib/data/database.dart` with every column, rule and index of [data-model.md](./data-model.md): `Place.id`, `Place.name`, `Place.nameKey` (unique), `Place.lastUsedAt`, `Place.updatedAt`, `Item.id`, `Item.name`, `Item.nameKey`, `Item.placeId`, `Item.photoFile`, `Item.createdAt`, `Item.updatedAt`, `Item.deletedAt`; schema version 1; open with `drift_flutter` in the support folder; run `build_runner` and export the schema to `app/drift_schemas/`
- [X] T011 [P] Create `app/test/support/test_database.dart` (in-memory database) and confirm one trivial query runs under `flutter test` on Windows; if the sqlite3 build hook fails, apply the fallback from [research.md](./research.md) (Tests) and note it there
- [X] T012 [P] Define `PhotoSource`, `PickedPhoto` and `Thumbnailer` from [contracts/app-interfaces.md](./contracts/app-interfaces.md) in `app/lib/data/photo_source.dart` and `app/lib/data/thumbnailer.dart`, with the real implementations (image_picker with `useAndroidPhotoPicker = true`; flutter_image_compress JPEG, shorter side 320 px, quality 80)
- [X] T013 [P] Create fakes in `app/test/support/fakes.dart`: a photo source returning a small test image, cancelling or throwing on demand; a thumbnailer that copies the file; a controllable clock
- [X] T014 Write failing tests in `app/test/data/photo_store_test.dart`: bytes copied unchanged with the original extension, thumbnail made, temporary names renamed only on success, files removed on failure (disk error simulated), orphan files removed
- [X] T015 Implement `PhotoStore` in `app/lib/data/photo_store.dart` (file layout from [data-model.md](./data-model.md), Photo files) until T014 passes
- [X] T016 Create providers for the database, `PhotoStore`, `PhotoSource`, `Thumbnailer`, clock and repositories in `app/lib/data/providers.dart`; wrap the app in `ProviderScope` in `app/lib/main.dart` and `app/lib/app.dart`; add `app/test/support/pump_app.dart` that pumps the app with the test database and fakes

**Checkpoint**: `flutter test` passes; the app still opens on the empty home screen.

## Phase 3: User Story 1 - Record an item with a photo (P1) 🎯 MVP

**Goal**: an item is recorded from the camera or the gallery in at most 3 taps, in the last-used place, and kept across restarts.

**Independent test**: record three items, close and reopen the app; all three are there with their photos.

- [X] T017 [P] [US1] Write failing tests in `app/test/data/item_repository_record_test.dart`: `record` stores `Item.photoFile` and both files, takes the place with the latest `Place.lastUsedAt` ([data-model.md](./data-model.md)) and updates it, has no place for the first item, leaves nothing on failure; `rename` trims, stores null for spaces only, cuts at 100 characters and updates `Item.nameKey` and `Item.updatedAt`; three items survive closing and reopening a file database
- [X] T018 [US1] Implement `record`, `rename`, `watchItem` and `watchRecent` in `app/lib/data/item_repository.dart` until T017 passes
- [X] T019 [P] [US1] Write failing widget tests in `app/test/features/record_item_test.dart` for scenarios US1-1 to US1-6: 1 tap in the app with the fake camera opens the item screen with the photo and no keyboard; same place as the previous item; "No place" on the first item; name kept without a save button (after leaving the screen too); gallery path; cancel records nothing; camera failure shows a message and leaves Gallery usable; storage failure shows a message
- [X] T020 [US1] Add the English text for this story to `app/lib/l10n/app_en.arb` (Add, Gallery, Unnamed item, No place, name field label, error messages)
- [X] T021 [US1] Implement the Add and Gallery buttons in `app/lib/features/home/home_screen.dart` and the item screen in `app/lib/features/item/item_screen.dart` (photo, name field saved after a short pause and on leaving, place row) until T019 passes
- [X] T022 [US1] On start-up in `app/lib/main.dart`, record a photo returned by `retrieveLost()`; test it in `app/test/features/record_item_test.dart` with the fake source

**Checkpoint**: an item can be recorded and named; it is on the item screen after a restart.

## Phase 4: User Story 2 - Choose or create the place (P1)

**Goal**: the owner picks or creates a place from the item screen; moving takes 3 taps.

**Independent test**: record an item, create "Attic box 3", record another item; it is in "Attic box 3".

- [X] T023 [P] [US2] Write failing tests in `app/test/data/place_repository_test.dart`: `findOrCreate` trims and limits `Place.name`, returns the existing place for the same `Place.nameKey` ([data-model.md](./data-model.md)); `watchPlaces` orders by `Place.lastUsedAt` and filters by word start; `move` in `ItemRepository` updates `Item.placeId`, `Item.updatedAt` and the place's `lastUsedAt`
- [X] T024 [US2] Implement `app/lib/data/place_repository.dart` and `move` in `app/lib/data/item_repository.dart` until T023 passes
- [X] T025 [P] [US2] Write failing widget tests in `app/test/features/place_sheet_test.dart` for scenarios US2-1 to US2-4, including "attic BOX 3" offering the existing place with no Create row, and a 3-tap move from home counted with the tester
- [X] T026 [US2] Add the place text to `app/lib/l10n/app_en.arb` and implement `app/lib/features/places/place_sheet.dart`, opened from the place row in `app/lib/features/item/item_screen.dart`, until T025 passes

**Checkpoint**: Stories 1 and 2 work together; a recorded item can be placed and moved.

## Phase 5: User Story 3 - Find an item (P1)

**Goal**: search by word start of name or place, ignoring case and accents; recent items when empty.

**Independent test**: with 20 items, find one by typing three letters of its name.

- [X] T027 [P] [US3] Write failing tests in `app/test/data/item_repository_search_test.dart`: word-start match on `Item.nameKey` or the place's `Place.nameKey` ([data-model.md](./data-model.md)), every query word must match, accents and case ignored, deleted items excluded, recent list limited to 50 newest; with 1,000 items each query returns in under 0.5 s
- [X] T028 [US3] Implement `watchSearch` in `app/lib/data/item_repository.dart` until T027 passes
- [X] T029 [P] [US3] Write failing widget tests in `app/test/features/search_test.dart` for scenarios US3-1 to US3-6, and the edge cases: "Unnamed item" and "No place" in tiles, long names shortened with "…", tapping a result opens it
- [X] T030 [US3] Add the search text to `app/lib/l10n/app_en.arb` ("Search", "Nothing found") and implement the search field and list in `app/lib/features/home/home_screen.dart` and `app/lib/features/home/item_tile.dart` until T029 passes; update `app/test/features/home/home_screen_test.dart` for the new home screen

**Checkpoint**: all P1 stories work; the app can be used for real.

## Phase 6: User Story 4 - Delete a mistake (P2)

**Goal**: delete at once with 5 seconds to undo; then the item and its photo are gone for good.

**Independent test**: delete and undo, then delete again and wait; gone after a restart.

- [X] T031 [P] [US4] Write failing tests in `app/test/data/item_repository_delete_test.dart` following the states in [data-model.md](./data-model.md) (`Item.deletedAt`): delete hides, undo restores name, place and photo, finish removes both files and clears `Item.name`, `Item.nameKey`, `Item.placeId`, `Item.photoFile`; `cleanUp` finishes deletes left by a closed app and removes orphan files
- [X] T032 [US4] Implement `delete`, `undoDelete`, `finishDelete` and `cleanUp` in `app/lib/data/item_repository.dart` until T031 passes; call `cleanUp` at start-up in `app/lib/main.dart`
- [X] T033 [P] [US4] Write failing widget tests in `app/test/features/delete_test.dart` for scenarios US4-1 to US4-3: no confirmation question, undo within 5 s, gone after the message closes and the app restarts
- [X] T034 [US4] Add the delete text to `app/lib/l10n/app_en.arb` and implement the delete action in `app/lib/features/item/item_screen.dart` with the undo message on the home screen until T033 passes

**Checkpoint**: all stories work independently and together.

## Phase 7: Polish and checks

- [X] T035 [P] Accessibility and display tests in `app/test/features/accessibility_test.dart`: light and dark contrast, largest text on a small screen, labels on buttons and photos for screen readers, on home, item screen and place sheet
- [X] T036 [P] Update `README.md` (what the app does now, release signing on the PC) and `docs/README.md` status
- [X] T037 Run every automatic step of [quickstart.md](./quickstart.md); build the release APK and verify its permissions, `allowBackup`, version code and signing certificate
- [X] T038 Commit, push and open a pull request; confirm all five checks pass and the CI APK is signed with the permanent key
- [X] T039 **Owner**: phone checks 1 to 17 of [quickstart.md](./quickstart.md), including installing a later CI build over the app without losing data (all passed, 2026-12-21)

## Dependencies

- Setup (T001-T007) → Foundational (T008-T016) → stories.
- US1 comes first: it creates the item screen that US2 and US4 extend, and the items that US3 finds.
- US2, US3 and US4 depend on US1 only. They touch `item_repository.dart` and the home or item screen, so they are best done one after the other in the order above.
- T007 (owner) blocks only T038's check of the CI signature; everything else can go ahead.
- Polish after all stories.

## Parallel work

- Setup: T002, T003, T004 together.
- Foundational: T008, T011, T012, T013 together.
- In each story, the repository test and the widget test (for example T017 and T019) can be written together, before either implementation.

## Implementation strategy

1. Setup and foundational phases, then US1: an installable app that records items (MVP).
2. Add US2 and US3: the app becomes useful for real.
3. Add US4, then polish.
4. Commit after each task or small group; push after each phase so CI runs.
