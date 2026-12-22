# Implementation Plan: Add and Find Items

**Branch**: `002-add-and-find-items` | **Date**: 2026-12-21 | **Spec**: [spec.md](./spec.md)

## Summary

The owner records an item by taking or picking a photo. The app copies the photo into its private folder, makes a thumbnail and saves the item at once in a local SQLite database (drift), in the last-used place. Name and place are edited on the item screen and saved as they change. The home screen searches names and places by word start, ignoring case and accents, through a normalised search key. Delete hides the item at once and offers undo for 5 seconds. A permanent signing key and disabled Android backup make the data survive updates without leaving the phone.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**: `drift` 2.36 with `drift_flutter` 0.3 and `sqlite3` 3.9, `image_picker` 1.2, `flutter_image_compress` 2.5, `flutter_riverpod` 3.5, `path_provider` 2.1, `uuid` 4.7. Details and licences in [research.md](./research.md).

**Storage**: SQLite database and photo files in the app's private support folder ([data-model.md](./data-model.md))

**Testing**: `flutter_test` with an in-memory drift database and fakes for camera, gallery and thumbnails; `mocktail`; manual phone checks in [quickstart.md](./quickstart.md)

**Target Platform**: Android 7.0 (API 24) and later; iOS 15 and later, build only

**Project Type**: mobile app

**Performance Goals**: item screen within 2 s of confirming a photo (SC-001); search results within 0.5 s per keystroke with 1,000 items (SC-002)

**Constraints**: offline, no account, no storage or camera permission, nothing copied off the phone (including Android backup), data kept across updates

**Scale/Scope**: thousands of items per phone; two screens and one sheet

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass: every read and write is local; no network code |
| II. No server | Pass: no server, no analytics |
| III. Consent | Pass: Android Auto Backup is switched off, so photos do not reach a cloud without consent; the gallery gives only the chosen photo |
| IV. Minimal interaction | Pass: add 3 taps, find 1 tap + typing, move 3 taps, delete with undo and no confirmation; tested |
| V. Compact by default | Not applicable: nothing is uploaded |
| VI. Test-first | Pass: no migration yet (schema version 1); the schema is exported so the first migration can be tested. Search key, recording, delete and persistence tests are written before the code |
| VII. Free and open source | Pass: all new packages are MIT, BSD-3 or Apache-2.0; enforced by the licence check |

Re-checked after design: no violation, so no complexity to justify.

## Project Structure

### Documentation (this feature)

```text
specs/002-add-and-find-items/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/app-interfaces.md
├── quickstart.md
├── tasks.md
└── checklists/requirements.md
```

### Source Code (repository root)

```text
app/
├── lib/
│   ├── main.dart                    # opens the database, runs start-up clean-up
│   ├── app.dart                     # themes, translations, providers
│   ├── data/
│   │   ├── database.dart            # drift tables and queries
│   │   ├── search_key.dart          # lower case, accents, punctuation
│   │   ├── photo_store.dart         # copies photos, makes thumbnails, removes files
│   │   ├── item_repository.dart
│   │   ├── place_repository.dart
│   │   ├── photo_source.dart        # image_picker behind an interface
│   │   ├── thumbnailer.dart         # flutter_image_compress behind an interface
│   │   └── providers.dart
│   ├── features/
│   │   ├── home/home_screen.dart    # search field, recent items or results, Add and Gallery
│   │   ├── home/item_tile.dart
│   │   ├── item/item_screen.dart    # photo, name, place, delete
│   │   └── places/place_sheet.dart  # pick or create a place
│   └── l10n/app_en.arb
├── test/
│   ├── data/                        # search key, repositories, photo store, persistence
│   ├── features/                    # screens, tap counts, accessibility
│   └── support/                     # fakes and test database
├── drift_schemas/                   # exported schema versions
└── android/app/src/main/
    ├── AndroidManifest.xml          # allowBackup false, data extraction rules
    └── res/xml/data_extraction_rules.xml
.github/workflows/ci.yml             # build_runner step, release signing from secrets
```

**Structure Decision**: one Flutter project in `app/`, with data code in `lib/data/` as foreseen by the delivery plan. `sync/` and `crypto/` come with their increments.

## Release signing

| Where | How |
|---|---|
| PC | `app/android/key.properties` (ignored by git) points to a keystore outside the repository |
| CI | four repository secrets: keystore in base64, store password, key alias, key password. The Android job writes them to files before building |
| Neither | debug key, as today (pull requests from forks) |

The owner keeps a backup copy of the keystore and its passwords. Losing them means future versions cannot be installed over the app without uninstalling, which deletes its data.

## Owner actions

1. Keep the keystore backup in a safe place (password manager or similar).
2. Approve adding the four signing secrets to the GitHub repository (a repository setting).
3. Phone checks in [quickstart.md](./quickstart.md).
