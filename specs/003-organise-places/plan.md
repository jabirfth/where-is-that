# Implementation Plan: Organise Places

**Branch**: `003-organise-places` | **Date**: 2026-12-22 | **Spec**: [spec.md](./spec.md)

## Summary

Each place gets an optional parent place and a removal marker. Paths are computed from an in-memory tree of live places and shown everywhere through one widget that shortens from the start. Search matches the item name or any place in the path. The place sheet adds recent places with paths, browsing into a place and creating inside it. A new Places screen shows what a place holds and offers rename, move and remove (with undo, children moving up). Lists gain a selection mode to move or delete several items with one undo. The database moves to schema version 2 through a migration written test-first against the exported version 1 schema.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**: unchanged from increment 1 (`drift` 2.36, `flutter_riverpod` 3.5, `image_picker` 1.2, `flutter_image_compress` 2.5, `uuid` 4.7). No new package. Details in [research.md](./research.md).

**Storage**: SQLite schema version 2 ([data-model.md](./data-model.md)); photo files unchanged

**Testing**: `flutter_test` with an in-memory drift database and the increment 1 fakes; drift's generated schema helpers for the migration test; manual phone checks in [quickstart.md](./quickstart.md)

**Target Platform**: Android 7.0 (API 24) and later; iOS 15 and later, build only

**Project Type**: mobile app

**Performance Goals**: paths updated within 1 s after changing a place holding 200 items (SC-004); search within 0.5 s per keystroke with 1,000 items, places nested 5 deep (SC-005)

**Constraints**: offline, no account, data kept across the update from increment 1 (SC-006), move 3 taps, group move of 10 items within 14 taps

**Scale/Scope**: thousands of items and a few hundred places per phone; one new screen (Places), changes to home, item screen and place sheet

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass: all reads and writes are local; no network code |
| II. No server | Pass: nothing added |
| III. Consent | Pass: nothing leaves the phone. Removing a place loses no data: its contents move up, with undo |
| IV. Minimal interaction | Pass: move stays at 3 taps (recent places with paths in the sheet); remove, group move and group delete use undo, not confirmation; tap counts tested |
| V. Compact by default | Not applicable: nothing is uploaded |
| VI. Test-first | Pass: the 1 → 2 migration test is generated from the exported schemas and written before `onUpgrade`; tree, sibling-name, remove/undo and group-action tests come before the code |
| VII. Free and open source | Pass: no new dependency |

Re-checked after design: no violation. The delivery plan's "three screens" guideline gains a Places screen. That is allowed by the constitution and asked for by FR-017.

## Project Structure

### Documentation (this feature)

```text
specs/003-organise-places/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/app-interfaces.md
├── quickstart.md
├── tasks.md                 # from /speckit-tasks
└── checklists/requirements.md
```

### Source Code (repository root)

```text
app/
├── build.yaml                         # + test_dir for drift migration tests
├── drift_schemas/app_database/        # + drift_schema_v2.json
├── lib/
│   ├── data/
│   │   ├── database.dart              # schema 2: parentId, deletedAt, index, onUpgrade
│   │   ├── place_tree.dart            # new: path, pathKeys, children, contains
│   │   ├── place_repository.dart      # tree, recent, create in parent, rename, move, remove, undo
│   │   ├── item_repository.dart       # placePath, search on path, in place, group move/delete
│   │   └── names.dart                 # matchesWords reused
│   ├── features/
│   │   ├── common/place_path.dart     # new: path text, shortened from the start
│   │   ├── common/item_list.dart      # new: shared list with selection (from home)
│   │   ├── common/selection_bar.dart  # new: count, Move, Delete, Close
│   │   ├── home/home_screen.dart      # Places button, selection, group undo
│   │   ├── home/item_tile.dart        # path, selected state, Select action
│   │   ├── item/item_screen.dart      # full path
│   │   ├── places/place_sheet.dart    # recent with paths, Open, create inside, Top level
│   │   └── places/places_screen.dart  # new: contents, rename, move, remove
│   └── l10n/app_en.arb                # new texts, separator, ellipsis
└── test/
    ├── drift/app_database/            # generated schema helpers and migration test
    ├── data/                          # place tree, place repository, item search and groups
    └── features/                      # place path, sheet, Places screen, selection, tap counts, accessibility
```

**Structure Decision**: same single Flutter project. Widgets shared by home and the Places screen move to `lib/features/common/`.

## Delivery order

1. Migration and schema 2 (test-first), with no change visible to the owner.
2. Place tree, paths in every list, search on paths (stories 1 and 2).
3. Place sheet: recent places, browse, create inside.
4. Places screen: contents, rename, move, remove with undo (stories 3 and 5).
5. Selection: group move and group delete with undo (story 4).
6. Accessibility, largest text, performance tests, version 0.3.0+3, phone checks.

Each step leaves the app working and the checks passing.

## Owner actions

1. Keep the increment 1 app with real data on the phone. The update check (quickstart #1) must install over it.
2. Phone checks in [quickstart.md](./quickstart.md).
