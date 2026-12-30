# Implementation Plan: Export and Import, Accessibility, Android Release

**Branch**: `007-export-import-release` | **Date**: 2026-12-30 | **Spec**: [spec.md](./spec.md)

## Summary

- **Export**: Settings makes one file with every item, place and photo. The file is streamed entry by entry, so its size does not matter:
  - a readable header;
  - a Data entry with the sync records of increment 3;
  - one entry per photo;
  - an End entry with a count and a SHA-256 hash.
- **Photos and protection**: photos are compressed as for the cloud (the default) or copied as kept. The owner can protect the file with its own passphrase. Each entry is then sealed with the AES-256-GCM format of increment 5, under an Argon2id key.
- **Saving and sharing**: the file is saved through the system "save as" screen, or shared to another app.
- **Import**:
  - Pass 1 reads the header and the Data entry and shows a summary.
  - Pass 2 checks the whole file before anything changes, staging the photos.
  - The photos are then stored, and one database transaction applies the sync merge of `[local, file]`.
  - Merging again changes nothing, and onto an empty phone it gives identical data. A failure at any point leaves the phone as it was.
  - The import runs while no sync runs, and is followed by one sync.
- **Accessibility**:
  - The new screens join the existing automated checks: contrast, labels, tap size, largest text.
  - Progress and errors are announced.
  - A TalkBack audit of the whole app is an owner check.
- **Release**: version 0.7.0+7.
  - CI keeps a signed App Bundle.
  - A privacy statement and the Play listing texts are written.
  - The owner publishes on Google Play internal testing, with the project's own key as app signing key.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**:
- New: `file_picker` 13.6.3 (MIT), to pick the file and to save it through the system screen from a stream.
- Existing:
  - `share_plus`;
  - `crypto` (SHA-256);
  - `cryptography` and `hashlib` (sealing, Argon2id);
  - `flutter_image_compress` (the photo compressor);
  - `drift`.
- Details in [research.md](./research.md).

**Storage**:
- No schema change (schema 4).
- In the app's cache:
  - `exports/` holds finished and partial files and is cleaned at start-up after a day;
  - `imports/` holds staged photos and is emptied after each import and at start-up.
- File format: [data-model.md](./data-model.md).

**Testing**: `flutter_test`, using:
- format round trips and every damage case, on a temporary directory;
- export then import between two simulated phones, checked field by field;
- merge onto a phone with data;
- faults: a cut between the photos and the transaction, out of space, cancel;
- import during a sync, with `FakeStore`;
- the injected fast KDF of increment 5;
- accessibility guideline tests for the new screens;
- an on-device export timing test;
- the owner checks in [quickstart.md](./quickstart.md).

**Target Platform**: Android 7.0 (API 24) and later, target API 36. iOS compiles; the file format is platform-neutral for increment 7.

**Project Type**: mobile app

**Performance Goals** (SC-004):
- 1,000 items and 200 photos export in under 1 minute with photos as kept, and under 4 minutes compressed.
- An import takes under 2 minutes.
- Screens keep drawing: records are worked out off the screen's isolate, and photos are handled one at a time.

**Constraints**:
- Export and import work offline and without an account.
- Nothing changes before the whole file has been checked.
- No partial file is offered.
- The passphrase is never stored or logged.
- Tap budgets are unchanged: export takes 3 taps to the share choice, import 2 taps besides picking the file.

**Scale/Scope**:
- Up to a few thousand items and several hundred photos; files up to a few GB with photos as kept.
- New code:
  - `lib/backup/` for the format, the exporter and the importer;
  - two screens and one Settings section;
  - small changes to the seal, the sync state, the sync engine and the photo store;
  - release files and documents.

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass. Export and import use only the phone and the files it picks. No network or account is needed. |
| II. No server | Pass. The file goes only where the owner sends it through the system screens. The privacy statement says the app collects nothing. |
| III. Consent | Pass. The export is made and sent only by the owner. Before it leaves the phone, the app states whether it is protected, and when it is not, that anyone with it can see its contents. Protection, when chosen, states that the file cannot be opened without the passphrase. The import states what happens to records on both sides before anything changes. |
| IV. Minimal interaction | Pass. Add, find and move are unchanged. Export and import live in Settings, within 3 taps. The TalkBack budget check is an owner check. |
| V. Compact by default | Pass. The Data entry is gzip, and photos are compressed by default. A file is not cloud data, so the photos-as-kept choice is allowed: it is the owner's explicit choice. Imported records reach the cloud only through the existing codec. |
| VI. Test-first | Pass. The format, export and import code (the constitution names export/import) is written against failing tests first, including damage and fault cases. |
| VII. Free and open source | Pass. `file_picker` is MIT. Google Play is a platform service the constitution accepts for Android. |

Re-checked after the design: no violation. One point is noted for Principle V. Its "compressed before upload" rule covers the cloud. The export file is compressed too, except for the photos the owner asks to keep as they are.

## Project Structure

### Documentation (this feature)

```text
specs/007-export-import-release/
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
├── pubspec.yaml                          # 0.7.0+7; + file_picker
├── lib/
│   ├── backup/                           # new, test-first
│   │   ├── export_format.dart            # ExportWriter, ExportReader, header, entries, errors
│   │   ├── exporter.dart                 # plan, run, progress, cancel
│   │   └── importer.dart                 # read, apply (all or nothing)
│   ├── crypto/seal.dart                  # + SealKind.export
│   ├── data/photo_store.dart             # + saveImported
│   ├── data/item_repository.dart         # start-up clean-up of exports/ and imports/
│   ├── data/providers.dart               # exporter, importer
│   ├── sync/sync_state.dart              # + exportForFile, applyImport
│   ├── sync/sync_engine.dart             # + exclusive
│   ├── features/
│   │   ├── settings/backup_section.dart  # new: Export, Import
│   │   ├── settings/settings_screen.dart # + the section
│   │   ├── backup/export_screen.dart     # new
│   │   └── backup/import_screen.dart     # new
│   └── l10n/app_en.arb                   # new texts
├── test/
│   ├── backup/                           # format, exporter, importer, faults, merge
│   ├── features/export_screen_test.dart
│   ├── features/import_screen_test.dart
│   └── features/accessibility_test.dart  # + the new screens
└── integration_test/export_speed_test.dart  # timing on a phone or emulator

PRIVACY.md                                # privacy statement for the Play listing
docs/release/play-listing.md              # listing, Data safety answers, rating, screenshots
docs/release/internal-testing.md          # owner steps in Play Console
.github/workflows/ci.yml                  # + signed App Bundle artifact
```

**Structure Decision**: the format, exporter and importer go in a new `lib/backup/` folder, next to `lib/sync/` and `lib/crypto/`, whose pieces they reuse. They hold no Flutter UI, so they are tested like the sync code.

## Delivery order

1. **Format** (test-first): writer and reader, plain and protected, and every damage case.
2. **Export**: records, photos in both choices, progress, cancel, space, and saving and sharing.
3. **Import**: summary, all-or-nothing apply, merge, photos, the sync exclusive section, and the faults.
4. **Screens and Settings**, with their widget tests and accessibility checks.
5. **Accessibility pass** over the whole app: announcements, then the TalkBack owner check.
6. **Release**: version, the App Bundle in CI, the privacy statement, the listing and the owner steps; then upload to internal testing.

## Complexity Tracking

No constitution violation to justify.
