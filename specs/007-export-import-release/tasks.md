# Tasks: Export and Import, Accessibility, Android Release

**Input**: Design documents from `/specs/007-export-import-release/`

**Tests**: required. Constitution VI names export/import code: its tests are written first and must fail before the code that makes them pass. Where automation is not possible, [quickstart.md](./quickstart.md) holds the written owner check.

**Format**: `[ID] [P?] [Story] Description`. `[P]` means the task can run in parallel with its neighbours (different files, no unfinished dependency).

**Paths and tools**:
- All paths are relative to the repository root.
- Run Flutter from `C:\dev\worktools\flutter\bin`, inside `app/`.

**Documents**:
- Interfaces: [contracts/app-interfaces.md](./contracts/app-interfaces.md).
- Decisions and packages: [research.md](./research.md).
- The file format and rules: [data-model.md](./data-model.md).

**Who writes what**: the format, the protection, the importer and the sync changes are written by the main session model (CLAUDE.md). Mechanical steps may go to a lighter sub-agent.

**Field citations** use the sections of data-model.md:
- `Layout.*` ("Layout")
- `Header.*` ("Header")
- `DataEntry.*` ("Data entry")
- `PhotoEntry.*` ("Photo entry")
- `EndEntry.*` ("End entry")
- `Protection.*` ("Protection")
- `Validation.*` ("Validation on import")
- `ImportSummary.*` ("Import summary")
- `Jobs.*` ("Export job and import job")
- `ImportRules.*` ("Import rules")

## Phase 1: Setup

- [X] T001 Set `version: 0.7.0+7` in `app/pubspec.yaml` and add `file_picker: 13.6.3`. Run `flutter pub get`, then `dart run tool/check_licenses.dart`: every package must be allowed (MIT for `file_picker` and its federated packages). Create the empty folders `app/lib/backup/`, `app/lib/features/backup/` and `app/test/backup/`.

## Phase 2: Foundational (blocks every story)

The file format and the hooks into existing code. At the end of this phase, the app behaves as in increment 5 for the owner.

- [X] T002 Write failing tests in `app/test/backup/export_format_test.dart` for a plain file, on a temporary directory:
  - **Round trip**: a header, a Data entry with places, items (live, deleted and purged) and a photo list, three Photo entries and the End entry. Covers data-model.md `Layout.magic`, `Layout.format`, `Layout.entry`, `Header.format`, `Header.madeAt`, `Header.appVersion`, `Header.photos`, `Header.protection` (null), `DataEntry.places`, `DataEntry.items`, `DataEntry.photos`, `DataEntry.missingPhotos`, `PhotoEntry.id` and `EndEntry.entries`.
  - **Streaming**: `photos()` yields entries one at a time, and the writer never holds more than one photo; checked with a 50 MB photo and a memory-light fake.
  - **Validation.notAnExport**: a JPEG, a gzip file, an empty file and a sync state file throw `NotAnExport`.
  - **Validation.newerVersion**: `Layout.format` 2 and `Header.format` 2 throw `NewerExport`.
  - **Validation.damaged**, each throwing `DamagedExport`:
    - a file cut at every entry boundary and in the middle of an entry;
    - a byte flipped in each part;
    - an unknown entry kind;
    - a length past the end;
    - bytes after the End entry;
    - a photo whose size or SHA-256 differs from `DataEntry.photos`;
    - a wrong `EndEntry.entries` or `EndEntry.sha256`;
    - a missing End entry.
- [X] T003 Implement `ExportWriter`, `ExportReader`, `ExportHeader`, `ExportData`, `PhotoChoice`, `PhotoInfo`, `NotAnExport`, `NewerExport` and `DamagedExport` in `app/lib/backup/export_format.dart`, per contracts/app-interfaces.md:
  - the snapshot records are encoded with the existing `PlaceRecord` and `ItemRecord` JSON of `app/lib/sync/snapshot.dart`, gzip from `app/lib/sync/codec.dart`, and SHA-256 from `crypto`, computed while streaming;
  - the writer writes to the target it is given; the partial-file naming is the exporter's job (T011).
  Done when T002 passes.
- [X] T004 [P] Add `SealKind.export` to `app/lib/crypto/seal.dart` (data-model.md `Protection.associatedData`), with tests in `app/test/crypto/seal_test.dart`: a round trip, and opening under `state` or under another name fails. The existing seal vectors still pass.
- [X] T005 [P] Write failing tests in `app/test/sync/sync_state_export_test.dart`, then add `exportForFile()` and `applyImport(Snapshot merged, Map<String, String> photoFiles)` to `app/lib/sync/sync_state.dart`:
  - `exportForFile` has no shared settings, and writes a deleted item as a final delete (data-model.md `DataEntry.items`);
  - `applyImport` runs in one transaction: records and photo attachments are applied together;
  - a photo is attached only to an item without a local photo file, with `photoIsCopy = false` (data-model.md `ImportRules.photos`);
  - an error inside it changes nothing;
  - the stamp clock observes the largest imported stamp (`ImportRules.stamps`).
- [X] T006 [P] Write failing tests in `app/test/sync/sync_exclusive_test.dart`, then add `exclusive<T>(Future<T> Function() work)` to `SyncEngine` in `app/lib/sync/sync_engine.dart` (data-model.md `ImportRules.sync`):
  - it waits for a running sync;
  - a `syncOnce` called meanwhile waits for `work` to end;
  - one sync is requested after `work`, also when it throws;
  - with no account it simply runs `work`.
- [X] T007 [P] Write failing tests in `app/test/data/photo_store_test.dart`, then add `saveImported(photoId, File staged, String ext)` to `PhotoStore` and `FilePhotoStore` in `app/lib/data/photo_store.dart`:
  - it moves the file into `photos/<photoId><ext>` and makes the thumbnail;
  - on error no file is left, and `RecordFailure` is thrown.
- [X] T008 [P] In `app/lib/data/item_repository.dart`, extend the start-up clean-up (data-model.md `Jobs.exportCleanup`, `Jobs.importStaging`): delete `exports/` files older than one day and everything in `imports/` and `file_picker` cache copies. Test this in `app/test/data/item_repository_cleanup_test.dart`, with an injected clock and cache directory.

## Phase 3: User Story 1 - Save everything to one file (Priority: P1) 🎯 MVP

**Goal**: Settings makes an export file and lets the owner save or share it, offline.

**Independent test**: with 50 items, 3 levels of places and 30 photos, in airplane mode, export and save the file. It opens with `ExportReader`, and the phone's data is unchanged.

- [X] T009 [US1] Write failing tests in `app/test/backup/exporter_test.dart`, with a fake compressor, a fake `Device` and a temporary cache directory:
  - `plan(compressed)` and `plan(original)` give counts of live items, live places and photos, and the size estimate of research.md, "Photo choice", per data-model.md `ImportSummary.contents`;
  - `run` writes a file that `ExportReader` reads back with the same records;
  - `compressed` passes each own photo through the compressor and copies a `photoIsCopy` photo as it is (data-model.md `PhotoEntry.compressed`); `original` copies the bytes (data-model.md `PhotoEntry.original`);
  - a live item whose photo file is missing counts in `DataEntry.missingPhotos` and the export still ends;
  - progress reports `done/total`;
  - cancel, a compressor failure and `NotEnoughSpace` (estimate plus 50 MB margin) leave no file in `exports/` (FR-007, data-model.md `Jobs.partialFile`);
  - the finished file is named `where-is-that-YYYY-MM-DD.wit` (with `-2` and so on if it exists), and is renamed from `.partial-<uuid>` only after `finish`.
- [X] T010 [US1] Write a failing test in `app/test/backup/exporter_offline_test.dart`: with no account and a `FakeStore` that throws on every call, the export completes and makes no cloud call (FR-002).
- [X] T011 [US1] Implement `Exporter`, `ExportPlan`, `CancelToken`, `NotEnoughSpace` and `ExportCancelled` in `app/lib/backup/exporter.dart`. The records are read through `SyncState.exportForFile`, and the records work runs off the screen's isolate (`runApart`). Add the provider in `app/lib/data/providers.dart`. Done when T009 and T010 pass.
- [X] T012 [P] [US1] Add every US1 text to `app/lib/l10n/app_en.arb`:
  - the section title;
  - Export;
  - the nothing-to-export note;
  - the counts;
  - the photo choice;
  - the size;
  - the unprotected warning of FR-006;
  - Make file, Cancel, progress, Share, Save to phone;
  - the failures (no space, cancelled).
  Run `flutter gen-l10n`.
- [X] T013 [US1] Write failing widget tests in `app/test/features/export_screen_test.dart`:
  - Settings → Export → Make file → Share takes 3 taps (SC-005);
  - the counts, the photo choice (compressed by default) and the size update with the choice;
  - the FR-006 warning shows while protection is off;
  - progress and Cancel;
  - Share calls the `shareFileProvider` fake with the file, and Save calls the `saveFileProvider` fake with a stream;
  - with no items, Export is disabled and the note shows (US1-5).
- [X] T014 [US1] Implement `app/lib/features/backup/export_screen.dart` and `app/lib/features/settings/backup_section.dart`, and add the section after Encryption in `app/lib/features/settings/settings_screen.dart`. It is shown with or without an account.
  - Wrap `share_plus` and `file_picker.saveFileFromStream` behind `shareFileProvider` and `saveFileProvider` in `app/lib/data/providers.dart` (research.md, "Saving and picking files").
  - The export keeps running while the owner leaves the screen. Settings shows its progress.
  Done when T013 passes.

**Checkpoint**: an export can be made and saved. This is the MVP.

## Phase 4: User Story 2 - Get everything back from the file (Priority: P1)

**Goal**: import a file: a summary first, then all-or-nothing merging.

**Independent test**: export from phone A and import on an empty phone B. The records are equal field by field, and searching for 10 known names finds them.

- [X] T015 [US2] Write failing tests in `app/test/backup/import_roundtrip_test.dart`, with two simulated phones (two databases and photo stores):
  - export 1,000 items, 100 places (3 levels) and 200 photos on A, then import on an empty B: `SyncState.export` of B equals that of A record for record, apart from device and `writtenAt` (SC-001, FR-009);
  - every photo is present, with the same bytes for `original` and the compressed bytes for `compressed`;
  - search finds 10 known names;
  - a second import changes no row and adds no file (SC-002, FR-010).
- [X] T016 [US2] Write failing tests in `app/test/backup/import_merge_test.dart`, per data-model.md `ImportRules.merge`:
  - on a phone with data, a record renamed after the export keeps its newer name;
  - a record only on the phone stays;
  - a record only in the file is added;
  - a deletion in the file removes an older live copy, but not a copy changed after the deletion;
  - an item under a place removed on the phone keeps a place (rule 4);
  - an item with a local photo keeps it;
  - `ImportPlan` counts the records on both sides (data-model.md `ImportSummary.onBoth`).
- [X] T017 [US2] Write failing tests in `app/test/backup/import_sync_test.dart`, with `FakeStore`:
  - an import started during a sync waits for it;
  - afterwards one sync uploads the imported records, compressed, and sealed when encryption is on;
  - with photo backup on, an imported photo the cloud lacks is uploaded, and one the cloud holds is not (data-model.md `ImportRules.photos`, FR-014).
- [X] T018 [US2] Implement `Importer`, `ImportPlan` and `ImportResult` in `app/lib/backup/importer.dart` (data-model.md `Jobs.importPasses`):
  - **pass 1**: `read` gives the summary;
  - **pass 2**: `apply` checks the whole file while staging photos in `imports/`, checks the space (twice the file size plus 50 MB), then stores the photos with `saveImported`;
  - then, inside `SyncEngine.exclusive`, `merge([local, file])` and `SyncState.applyImport`;
  - finally it empties `imports/` and deletes the picked cache copy.
  Add the provider. Done when T015 to T017 pass.
- [X] T019 [P] [US2] Add every US2 text to `app/lib/l10n/app_en.arb`:
  - Import;
  - Made on;
  - the contents;
  - the merge note of US2-3;
  - Import button, progress;
  - the result (added, changed);
  - the errors of data-model.md `Validation`.
  Run `flutter gen-l10n`.
- [X] T020 [US2] Write failing widget tests in `app/test/features/import_screen_test.dart`:
  - Settings → Import → [picker fake returns a file] → Import takes 2 taps besides picking (SC-005);
  - the summary shows the date and contents before anything changes;
  - the merge note shows only on a phone with data;
  - after the result, search shows the new items;
  - each `Validation` case shows its message, and the data is unchanged.
- [X] T021 [US2] Implement `app/lib/features/backup/import_screen.dart` and the Import entry in `app/lib/features/settings/backup_section.dart`. Wrap `file_picker.pickFiles(type: FileType.any)` behind `pickFileProvider`. Done when T020 passes.

**Checkpoint**: export then import gives identical data, which is the first half of the "done when".

## Phase 5: User Story 4 - Use the whole app with a screen reader and large text (Priority: P1)

**Goal**: every screen, old and new, works with a screen reader, at the largest text size, with enough contrast and touch size.

**Independent test**: the accessibility suite passes for every screen, and the TalkBack owner check passes.

- [X] T022 [P] [US4] Extend `app/test/features/accessibility_test.dart` to the backup section and to the export and import screens in each state (summary, running, done, error): contrast in both themes, labelled tap targets of Android size, and the largest text (2.0) on a 320 × 568 dp screen with every action reachable (FR-017 to FR-020).
- [X] T023 [US4] Write failing tests in `app/test/features/announcements_test.dart`:
  - export and import progress, results and errors are live regions read once;
  - the undo offer after a delete is announced;
  - sync notices are announced when they appear.
  Then add the missing `Semantics(liveRegion: true)` in `app/lib/features/backup/*.dart`, `app/lib/features/home/sync_notice.dart` and the delete undo snack bar.
- [X] T024 [US4] Review every screen in `app/lib/features/` for screen-reader labels and reading order: icon buttons with tooltips, photos with descriptions, list rows read in a useful order, and decorative images excluded. Fix the gaps, adding a test in `app/test/features/accessibility_test.dart` for each one fixed.
- [X] T025 [P] [US4] Check that the tap-count tests of increments 1 and 2 pass unchanged (FR-026, SC-010).

## Phase 6: User Story 5 - Testers install the app (Priority: P1)

**Goal**: everything needed to publish on Google Play internal testing is ready; the upload itself is an owner step (T040).

**Independent test**: the signed App Bundle builds in CI with version code 7 and target API 36. The listing, privacy statement and owner steps are complete.

- [X] T026 [US5] In `.github/workflows/ci.yml`, make the Android build job also run `flutter build appbundle --release` with the permanent key, and keep `app-release.aab` as an artifact next to the APK. Check locally that `bundletool` or `aapt2 dump badging` on the bundle's APK shows version code 7, version name 0.7.0 and target SDK 36.
- [X] T027 [P] [US5] Write `PRIVACY.md` at the repository root (FR-023). It says:
  - the app collects no data and runs no server;
  - items, places and photos stay on the phone;
  - the optional cloud backup goes only to the owner's own Google Drive app folder;
  - exports go only where the owner sends them;
  - there are no ads and no analytics;
  - how to contact the developer: the developer's contact as published on the Play listing, with no address in the repository.
- [X] T028 [P] [US5] Write `docs/release/play-listing.md`:
  - app name;
  - short description (80 characters at most);
  - full description;
  - category;
  - the screenshot list (home, item, places, settings, export), with how to take them on the emulator with `adb exec-out screencap -p`;
  - Data safety answers (no data collected or shared);
  - content rating answers;
  - target audience;
  - app access (no sign-in needed).
- [X] T029 [P] [US5] Write `docs/release/internal-testing.md`, the owner steps per research.md, "Google Play internal testing":
  - create the developer account and verify a device;
  - create the app `com.ilfaitout.whereisthat`;
  - in Play App Signing, choose **Change key** and upload the permanent key with PEPK **before the first upload**;
  - the privacy policy URL;
  - the internal testing track and testers list;
  - upload the App Bundle from CI;
  - share the opt-in link;
  - for each later version, raise the version code.
- [ ] T030 [US5] Ask the owner whether to turn on GitHub Pages for `PRIVACY.md` (a repository settings change, CLAUDE.md). Record the chosen privacy policy URL in `docs/release/internal-testing.md`.
- [X] T031 [P] [US5] Check that the release manifest asks for no new permission compared with 0.6.0 (FR-024): `aapt2 dump permissions` on the release APK. Record the list in `docs/release/play-listing.md`.

## Phase 7: User Story 6 - A bad file never costs data (Priority: P1)

**Goal**: no bad file or interruption changes or loses local data.

**Independent test**: each fault of the spec leaves a database and photo folder that are byte-identical in content to before.

- [X] T032 [US6] Write fault tests in `app/test/backup/import_faults_test.dart`. Each one compares `SyncState.export` and the list of photo files before and after (SC-003, FR-011):
  - every `Validation` case through `Importer.read` and `Importer.apply`;
  - a photo store failure on the third photo;
  - `NotEnoughSpace` before staging;
  - a database error inside `applyImport`;
  - an "app killed" after the photos were stored and before the transaction: then the start-up clean-up (T008) removes them, and the data equals the data before;
  - the picked cache copy and `imports/` are empty after each case.
- [X] T033 [US6] Fix what T032 finds in `app/lib/backup/importer.dart` and `app/lib/sync/sync_state.dart`. Done when T032 passes.
- [X] T034 [P] [US6] Write tests in `app/test/backup/export_faults_test.dart`: an export cancelled, failing on a photo, or running out of space at each stage leaves no file in `exports/`, and a stale `.partial-*` is removed at start-up.

## Phase 8: User Story 3 - Protect the file (Priority: P2)

**Goal**: the owner can protect an export with its own passphrase.

**Independent test**: a protected file reveals no name or image without the passphrase, and imports identically with it.

- [X] T035 [US3] Write failing tests in `app/test/backup/export_protection_test.dart`, with the fast KDF of increment 5:
  - a protected round trip (data-model.md `Protection.key`, `Protection.associatedData`, `Protection.check`, `Header.protection`);
  - the header shows `madeAt` and that the file is protected, and no count;
  - a scan of the whole file finds none of 20 known item and place names, and no JPEG start marker;
  - a wrong passphrase throws `WrongSecret`, not `DamagedExport`;
  - a flipped byte in any sealed body throws `DamagedExport`;
  - two Photo entries swapped throw `DamagedExport`;
  - a passphrase under 12 characters is refused (data-model.md `Protection.passphraseRule`);
  - each entry adds exactly 48 bytes (`Protection.overhead`).
- [X] T036 [US3] Add protection to `ExportWriter` and `ExportReader` in `app/lib/backup/export_format.dart`, and the `passphrase` argument to `Exporter.run` and `Importer.read`:
  - Argon2id runs through the injected `Kdf`, off the UI isolate;
  - the passphrase is never stored, logged or kept after the call.
  Done when T035 passes.
- [X] T037 [P] [US3] Add the US3 texts to `app/lib/l10n/app_en.arb`:
  - the protect switch;
  - the intro that the file cannot be opened without the passphrase, which cannot be recovered;
  - the import passphrase prompt;
  - the wrong-passphrase message.
  Run `flutter gen-l10n`.
- [X] T038 [US3] Write failing widget tests, then wire the screens:
  - **Export** (`app/test/features/export_screen_test.dart`): turning protection on opens `PassphraseScreen` with the protect intro, and the FR-006 warning gives way to the protected note;
  - **Import** (`app/test/features/import_screen_test.dart`): a protected file asks for the passphrase before the contents; a wrong one shows the message and changes nothing.
  Implement both in `app/lib/features/backup/export_screen.dart` and `app/lib/features/backup/import_screen.dart`, and extend T022's accessibility cases to the passphrase states.

## Phase 9: Polish & cross-cutting

- [ ] T039 [P] Write `app/integration_test/export_speed_test.dart`, run by `app/tool/integration_tests.sh`:
  - it seeds 1,000 items and 200 camera-like photos;
  - it times export in both choices and the import, and prints `Export compressed: … ms`, `Export original: … ms` and `Import: … ms`;
  - on a phone it checks SC-004; on the emulator only that each run ends.
  Add the metric prefixes to the script's report filter.
- [ ] T040 [P] Update:
  - `README.md`: an "Export and import" section (what the file holds, the photo choice, protection, merging), and the status 0.7.0;
  - the status in `docs/README.md`, and index `docs/release/`;
  - `docs/plans/2026-12-20-where-is-that-plan.md`: `file_picker` row and status item for increment 6.
- [ ] T041 Run every automatic step of [quickstart.md](./quickstart.md): analyze, the whole suite, the licence check, `tool/integration_tests.sh` on the emulator, and both release builds (version code 7, target API 36, no new permission).
- [ ] T042 Commit, push and open a pull request; confirm that every CI check passes, including the iOS build and the App Bundle artifact.
- [ ] T043 **Owner**: phone checks 1 to 8 of [quickstart.md](./quickstart.md) on two phones, including the TalkBack pass and the SC-004 timings.
- [ ] T044 **Owner**: publish on internal testing following `docs/release/internal-testing.md` (quickstart check 9): a tester installs from the invitation, then updates to a second build and keeps their data (SC-009).

## Dependencies

- Setup (T001) → Foundational (T002 to T008) → stories.
- Within the foundational phase:
  - T002 before T003.
  - T004 to T008 are independent of each other and of T003.
- **US1** needs T003, T005 and T008.
- **US2** needs US1 (it imports files the exporter makes) and T005 to T007.
- **US4** needs the screens of US1 and US2. Its review of the older screens (T024) can start at any time.
- **US5**: T026 to T031 can start at any time after T001.
- **US6** needs US2 (T032, T033) and US1 (T034).
- **US3** (P2) needs US1 and US2 and T004. It comes after the P1 stories, but before the upload, so that the published build has every feature.
- Polish comes after all stories. T044 needs the merged App Bundle from T042, and comes after T043.

## Parallel work

- Foundational: T004 to T008 together, alongside T002 and T003.
- US1: T012 alongside T009 to T011.
- US2: T019 alongside T015 to T018.
- US4: T022 and T025 together. T024 alongside any story.
- US5: T027 to T029 and T031 together, alongside US2 to US4.
- US6: T034 alongside T032 and T033.
- Polish: T039 and T040 together.

## Implementation strategy

The phases follow the priorities of the spec. The recommended working order is:

1. Foundational: a tested file format and the hooks into sync, the photo store and the start-up clean-up, with the app unchanged for the owner.
2. US1 (MVP): the export can be made, saved and shared offline.
3. US2 and US6: import with every fault case. This meets "export then import gives identical data".
4. US3: protection, on the same format.
5. US4: the accessibility pass over the whole app.
6. US5 and polish: the release build, documents and the upload. This meets "published for testing".
7. Commit after each task or small group, and push after each phase so CI runs.
