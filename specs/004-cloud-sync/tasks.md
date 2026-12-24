# Tasks: Cloud Sync

**Input**: Design documents from `/specs/004-cloud-sync/`

**Tests**: required. Constitution VI asks for failing tests before migration, merge and compression code, and an automated test for each acceptance scenario. Where automation is not possible, [quickstart.md](./quickstart.md) holds the written manual check. In each phase, tests are written first and must fail before the code that makes them pass.

**Format**: `[ID] [P?] [Story] Description`. `[P]` means the task can run in parallel with its neighbours (different files, no unfinished dependency).

All paths are relative to the repository root. Run Flutter from `C:\dev\worktools\flutter\bin`, inside `app/`. Interfaces are in [contracts/app-interfaces.md](./contracts/app-interfaces.md), and decisions and package APIs are in [research.md](./research.md). Sync, merge and compression code is written by the main session model (CLAUDE.md); mechanical steps may go to a lighter sub-agent.

## Phase 1: Setup

- [X] T001 Add `google_sign_in` ^7.2.0, `extension_google_sign_in_as_googleapis_auth` ^3.0.0, `googleapis` ^19.0.0, `http` and `crypto` to `app/pubspec.yaml`, and set `version: 0.4.0+4`. Run `flutter pub get`, then `dart run tool/check_licenses.dart`: every new package and its transitive dependencies must pass.
- [X] T002 [P] Create `app/lib/sync/google_config.dart` with the web client ID from [docs/analysis/2026-12-24-google-cloud-setup.md](../../docs/analysis/2026-12-24-google-cloud-setup.md) as `serverClientId`, with a comment saying it is not secret. Commit it alone first. If `.githooks/pre-commit` refuses it, stop and ask the owner.

## Phase 2: Foundational (blocks every story)

- [X] T003 Add the schema 3 columns and table from [data-model.md](./data-model.md) to `app/lib/data/database.dart`:
  - places: `Place.nameAt`, `Place.parentAt`, `Place.deletedChangedAt`;
  - items: `Item.photoId`, `Item.nameAt`, `Item.placeAt`, `Item.deletedChangedAt`, `Item.purged`;
  - the new `LocalSettings` table.

  Set `schemaVersion` to 3, with no step yet. Run `dart run build_runner build` and `dart run drift_dev make-migrations` to export `app/drift_schemas/app_database/drift_schema_v3.json` and the generated helpers.
- [X] T004 Write the failing 2 → 3 migration test in `app/test/drift/app_database/migration_test.dart`. Follow the initial values in [data-model.md](./data-model.md):
  - `Place.nameAt`, `Place.parentAt`, `Item.nameAt` and `Item.placeAt` take `updatedAt`;
  - `Place.deletedChangedAt` and `Item.deletedChangedAt` take `deletedAt ?? updatedAt`;
  - `Item.photoId` is the stem of `Item.photoFile`;
  - `Item.purged` is true exactly for deleted rows without `photoFile`;
  - every other column is unchanged;
  - the foreign-key check is clean.
- [X] T005 Implement `from2To3` in `app/lib/data/database.dart`, using `TableMigration` with column transformers and creating `local_settings`. Done when T004 passes.
- [X] T006 [P] Write failing tests, then implement `StampClock` in `app/lib/data/stamp_clock.dart` and `app/test/data/stamp_clock_test.dart`:
  - each stamp is `max(now in ms, last + 1)` and strictly increasing, even when the clock goes back;
  - `observe(stamp)` moves the clock past remote stamps;
  - the clock is seeded at start-up with the highest stamp in the database.

  Provide it through `app/lib/data/providers.dart` in place of `_millis()`.
- [X] T007 Write failing tests in `app/test/data/item_repository_stamps_test.dart` and `app/test/data/place_repository_stamps_test.dart`. Each action must set only its own detail stamp, from `StampClock`, plus `updatedAt`:
  - rename → `Item.nameAt` / `Place.nameAt`;
  - move, group move and undo, and the children moved by a removal → `Item.placeAt` / `Place.parentAt`;
  - delete, group delete, undo delete, remove place and undo remove → `deletedChangedAt`;
  - `finishDelete` sets `Item.purged` and changes no detail stamp;
  - `undoDelete` works for an item with no `photoFile` and is refused when `Item.purged` is set;
  - `record` sets `Item.photoId`.
- [X] T008 Update `app/lib/data/item_repository.dart` and `app/lib/data/place_repository.dart` to pass T007. `cleanUp` uses `Item.purged`, and `ItemView.photoFile` becomes nullable. Run the whole increment 1 and 2 suite: it must pass unchanged, apart from fixes for the nullable photo.
- [ ] T009 [P] Write failing tests, then implement `LocalSettings` access in `app/lib/data/local_settings.dart` and `app/test/data/local_settings_test.dart`:
  - typed getters and setters for every key in [data-model.md](./data-model.md) (LocalSettings);
  - `deviceId` is created once and kept;
  - changing `account` to another value clears `uploadedHash` and every `seen:` key.
- [ ] T010 [P] Write failing tests in `app/test/sync/codec_test.dart`:
  - `Codec.encode` gives the same bytes for the same data whatever the key and record order (canonical JSON);
  - a round trip gives back the data;
  - the output starts with the gzip magic bytes;
  - truncated, bit-flipped and non-gzip input raise `DamagedFile`;
  - `CompressedBlob` cannot be built outside the codec (checked by a compile-time `analyze` test).
- [ ] T011 Implement `app/lib/sync/codec.dart` from the contract. Done when T010 passes.
- [ ] T012 [P] Write failing tests in `app/test/sync/snapshot_test.dart` for the file format in [data-model.md](./data-model.md) (Sync file):
  - JSON round trip of places, items and `settings`;
  - a purged record carries only `id`, `deleted` and `deletedAt`;
  - an unknown higher `format` is reported as `NewerFormat`;
  - a missing required field is reported as `DamagedFile`.
- [ ] T013 Implement `app/lib/sync/snapshot.dart`. Done when T012 passes.
- [ ] T014 Write failing tests in `app/test/sync/merge_test.dart` for merge rules 1 to 3 in [data-model.md](./data-model.md):
  - the later stamp wins for each detail;
  - a tie is decided by value;
  - phone A's rename and phone B's move both survive;
  - a deletion wins only when it is later than every detail, and an edit after it brings the item back with the latest details;
  - a purged copy contributes only its deletion;
  - `createdAt` is the minimum, `photo` the first value that is not null, `lastUsedAt` the maximum.
- [ ] T015 Implement `merge` (rules 1 to 3, without repairs yet) in `app/lib/sync/merge.dart` as a pure function. Done when T014 passes.
- [ ] T016 [P] Create `CloudStore`, `CloudFile` and `CloudFailure` in `app/lib/sync/cloud_store.dart`, and `FakeStore` in `app/test/support/fake_store.dart`. `FakeStore` keeps files in memory, computes their md5, records every write, and can be scripted to fail, cut a write short or return damaged bytes.
- [ ] T017 Write failing tests in `app/test/sync/sync_state_test.dart`:
  - `export` reads every item, place and deletion into a `Snapshot`, with purged items exported as tombstones;
  - `apply` writes a merged snapshot in one transaction, recomputes `nameKey` and `updatedAt`, calls `StampClock.observe`, and leaves local photo files untouched;
  - an exception during `apply` changes nothing.
- [ ] T018 Implement `app/lib/sync/sync_state.dart`. Done when T017 passes.

**Checkpoint**: `flutter test` passes. The app looks and works exactly as in increment 2, on a database upgraded from version 2.

## Phase 3: User Story 1 - Connect my Google Drive (P1) 🎯 MVP

**Goal**: there is no account step at first launch. A one-time offer appears after the first item, and connecting uploads a compressed copy to the hidden app folder.

**Independent test**: on a fresh install, no account question appears. Record an item, accept the offer and connect: Settings shows "Connected", the account and the last sync time, and the Drive app folder holds one compressed file.

- [ ] T019 [P] [US1] Create the `Account` interface in `app/lib/sync/account.dart`, and `FakeAccount` in `app/test/support/fake_account.dart`. `FakeAccount` can be set to connect, cancel, refuse access or have expired access.
- [ ] T020 [P] [US1] Write failing tests in `app/test/sync/drive_store_test.dart` using `http` `MockClient`:
  - `list` sends `spaces=appDataFolder` and pages through `nextPageToken`;
  - `write` creates a file with `parents: ['appDataFolder']` when it is new and updates it otherwise, with gzip bytes as the body;
  - `read` uses `alt=media`;
  - HTTP and socket errors map to `CloudFailure` (offline, 401/403 auth → signInNeeded, 403 `storageQuotaExceeded` → driveFull, other → unknown).
- [ ] T021 [US1] Implement `DriveStore` in `app/lib/sync/drive_store.dart` on `googleapis` Drive v3. Done when T020 passes.
- [ ] T022 [US1] Implement `GoogleAccount` and `UnsupportedAccount` in `app/lib/sync/account.dart`, with the flow from [research.md](./research.md) (Sign-in and Drive access):
  - `initialize` with `serverClientId` from `google_config.dart`;
  - `restore` uses `attemptLightweightAuthentication`, only when `LocalSettings.account` is set;
  - `connect` uses `authenticate` then `authorizeScopes([drive.appdata])`;
  - `client` uses `authorizationForScopes`, then `authClient`;
  - `signOut` never revokes.

  Choose the implementation by platform in `app/lib/data/providers.dart`. There is no unit test for the Google calls: they are checked by hand in quickstart step 1.
- [ ] T023 [US1] Write failing tests in `app/test/sync/sync_engine_test.dart`, for upload only, with `FakeStore` and `FakeAccount`:
  - when not connected, `syncOnce` makes no call to the store;
  - after connecting, one file `state-<deviceId>.json.gz` is written;
  - every `FakeStore` write came through `Codec` (SC-001);
  - a second sync with no change writes nothing (SC-004);
  - `lastSyncAt` is saved.
- [ ] T024 [US1] Implement the upload path of `SyncEngine.syncOnce` and `status` in `app/lib/sync/sync_engine.dart`: single flight, never throws. Done when T023 passes.
- [ ] T025 [P] [US1] Write failing widget tests in `app/test/features/backup_offer_test.dart`:
  - a fresh start shows no account question;
  - the offer appears once after the first item is recorded;
  - "Not now" hides it for good and sends nothing;
  - "Back up" with a cancelled or refused account leaves "Not connected";
  - a successful connect shows that the app sees only its own hidden folder, then Settings shows the account and the last sync time;
  - at most 4 taps outside Google's screens (SC-009).
- [ ] T026 [US1] Add the offer card to `app/lib/features/home/home_screen.dart`. Add the first version of `app/lib/features/settings/settings_screen.dart`: connection state, account, last sync, and Connect. Add the Settings button in the home app bar and the texts in `app/lib/l10n/app_en.arb`. Done when T025 passes.
- [ ] T027 [US1] Start the engine in `app/lib/main.dart`: initialize the account and restore it silently. A failure must not stop the app from opening.

**Checkpoint**: on the phone, connecting uploads one compressed file (quickstart step 1).

## Phase 4: User Story 2 - Get everything back after a reinstall (P1)

**Goal**: connecting a fresh install restores every item, place and deletion from the cloud, merged with anything recorded before connecting. Missing photos show a placeholder.

**Independent test**: with 50 items synced, reinstall, record one item and connect: all 51 items are there with their paths, deleted items stay gone, and restored items show placeholders.

- [ ] T028 [US2] Write failing tests in `app/test/sync/sync_engine_test.dart`, for download and merge:
  - a fresh device whose cloud holds another device's file ends with identical items, places and deletions;
  - items recorded before connecting are kept and uploaded;
  - files whose md5 is in `seen:` are not downloaded again;
  - 1,000 items restore within 30 s with `FakeStore` (SC-002 baseline).
- [ ] T029 [US2] Extend `syncOnce` with list, read of unseen files, decode, merge with the local snapshot, `apply`, and then the upload, in the order given in the contract. Done when T028 passes.
- [ ] T030 [P] [US2] Write failing widget tests in `app/test/features/placeholder_test.dart`. An item with no `Item.photoFile`:
  - shows the placeholder in the recent items, search results, a place's contents and the item screen;
  - can be renamed, moved, deleted and undone;
  - its screen-reader label still names the item.
- [ ] T031 [US2] Show the placeholder when `photoFile` is null in `app/lib/features/home/item_tile.dart` and `app/lib/features/item/item_screen.dart`, reusing the fallback in `ItemPhoto`. Done when T030 passes.

**Checkpoint**: quickstart step 3 (reinstall) can be checked on the phone.

## Phase 5: User Story 3 - Two phones stay in step (P1)

**Goal**: phones that edit offline in any order end with identical data. Nothing is lost when a place is removed on one phone and used on the other.

**Independent test**: quickstart step 4 on two phones; randomised multi-device tests in CI.

- [ ] T032 [US3] Write failing tests in `app/test/sync/merge_test.dart` for merge rule 4 (repairs) in [data-model.md](./data-model.md):
  - an item put offline in a place removed on the other phone ends in the nearest live ancestor, or with "No place" (FR-012);
  - a place under a removed place moves up;
  - phones that moved two places into each other end with no cycle, and the place with the highest `Place.parentAt` ends at the top level;
  - running the repair twice changes nothing.
- [ ] T033 [US3] Implement the repairs in `app/lib/sync/merge.dart`. Done when T032 passes.
- [ ] T034 [US3] Write randomised property tests in `app/test/sync/merge_property_test.dart`, using a fixed seed list plus one random seed printed on failure. Generate 3 to 5 simulated devices doing random offline creates, renames, moves, deletes, undos and place removals. Merging their snapshots must give:
  - the same result in any order and grouping, and after merging a snapshot twice;
  - no live item lost and no cycle.

  Run at least 500 cases per test run.
- [ ] T035 [US3] Write two-device tests in `app/test/sync/two_devices_test.dart`. Two engines with separate in-memory databases share one `FakeStore`. They edit offline, then sync in alternating and random orders until no change remains. Both databases must end identical and each engine must write only its own file (FR-010). The rename-plus-move example from the spec must be covered. An item from the other device shows a placeholder.

**Checkpoint**: SC-003 holds in CI.

## Phase 6: User Story 4 - See and control sync in Settings (P2)

**Goal**: Settings shows the state and the problem, and offers Sync now and Disconnect. It states that photos are not copied and which action deletes the cloud copy.

**Independent test**: Sync now updates the last sync time. Disconnect states its consequence and stops uploads. Reconnecting sends the changes made meanwhile.

- [ ] T036 [P] [US4] Write failing widget tests in `app/test/features/settings_screen_test.dart`:
  - connected and not-connected states, with account and last sync;
  - Sync now shows progress, then the new time;
  - each problem code from [data-model.md](./data-model.md) (`LocalSettings.problem`) has its plain message and action;
  - the note that photos stay on this phone;
  - the warning that removing the app from Google Drive's app list deletes the cloud copy;
  - Disconnect states its consequence before acting, then shows "Not connected";
  - on iOS (`UnsupportedAccount`), the section says iPhone backup comes later.
- [ ] T037 [US4] Write failing engine tests in `app/test/sync/sync_engine_test.dart`:
  - after disconnect, no store call is made and the cloud file is still there;
  - after reconnecting the same account, the changes made meanwhile are uploaded;
  - connecting another account starts from that account's folder (no `seen:` reuse).
- [ ] T038 [US4] Complete `app/lib/features/settings/settings_screen.dart` and `SyncEngine.disconnect` in `app/lib/sync/sync_engine.dart`, with the texts in `app/lib/l10n/app_en.arb`. Done when T036 and T037 pass.

## Phase 7: User Story 5 - Sync works without thinking about it (P2)

**Goal**: sync runs by itself, in groups, and no failure ever changes local data.

**Independent test**: 20 edits in one minute give at most 2 uploads. No change means no upload. A network cut during a sync leaves local data unchanged, and the next sync completes.

- [ ] T039 [P] [US5] Write failing tests in `app/test/sync/sync_scheduler_test.dart`, with a fake clock and fake lifecycle:
  - a sync runs when the app starts and when it comes back to the foreground;
  - a sync runs 60 s after the last change, and at most 5 min after the first change while edits continue (FR-007, SC-006);
  - a change during a sync triggers one more sync;
  - a sync due within 6 s of a deletion waits until the undo time ends, and an undone deletion is never uploaded (FR-013);
  - nothing runs when not connected.
- [ ] T040 [US5] Implement `app/lib/sync/sync_scheduler.dart` on drift's table-update stream and `AppLifecycleListener`, and start it from `app/lib/main.dart`. Done when T039 passes.
- [ ] T041 [US5] Write failing fault tests in `app/test/sync/sync_faults_test.dart`, using `FakeStore` scripting. Cover: offline at list, at read and at write; a write cut short; signInNeeded; driveFull; a damaged file from another device; a newer-format file; an exception inside `apply`. For each case:
  - the local database is byte-for-byte unchanged, except `LocalSettings.problem` and `LocalSettings.lastSyncAt`;
  - the other files in the store are unchanged;
  - the right problem code is recorded;
  - the next healthy sync completes and clears the problem (SC-008).
- [ ] T042 [US5] Make `syncOnce` pass T041. Damaged and newer files are skipped, and the rest are still merged. Problems are recorded and cleared.
- [ ] T043 [P] [US5] Write failing widget tests in `app/test/features/sync_notice_test.dart`:
  - signInNeeded, driveFull and newerVersion show a small non-blocking notice on the home screen that opens Settings;
  - offline shows no notice.
- [ ] T044 [US5] Add the notice to `app/lib/features/home/home_screen.dart`. Done when T043 passes.
- [ ] T045 [US5] Run decode, merge and export in `Isolate.run`. Add a test in `app/test/sync/sync_engine_test.dart` with 5,000 items checking that a sync completes and that the UI isolate is never blocked for more than 100 ms.

## Phase 8: Polish and checks

- [ ] T046 [P] Add a test in `app/test/sync/compression_size_test.dart` that prints the compressed and raw sizes of 1,000 realistic items and asserts that the compressed size is at most one third (SC-005).
- [ ] T047 [P] Extend `app/test/features/accessibility_test.dart` to Settings, the offer card, the notice and the placeholder: light and dark contrast, largest text on a small screen with every action reachable, and screen-reader labels.
- [ ] T048 [P] Check that the increment 1 and 2 tap-count tests still pass unchanged (SC-010) and that the whole suite passes with no network (SC-007).
- [ ] T049 [P] Update `README.md` (cloud backup, how to connect, what is not synced yet), the status in `docs/README.md`, and `docs/plans/2026-12-20-where-is-that-plan.md`.
- [ ] T050 Run every automatic step of [quickstart.md](./quickstart.md); `make-migrations` must leave no diff. Build the release APK and check version code 4. The only new permission is `INTERNET`, if the Google packages add it.
- [ ] T051 Commit, push and open a pull request; confirm that every CI check passes, including the iOS build.
- [ ] T052 **Owner**: phone checks 1 to 7 of [quickstart.md](./quickstart.md) on two phones, starting by installing over the increment 2 app with real data.

## Dependencies

- Setup (T001-T002) → Foundational (T003-T018) → stories.
- Within the foundational phase:
  - T004 fails before T005, and T007 before T008.
  - T010 → T011, T012 → T013, T014 → T015, T017 → T018.
  - T018 needs T008, T013 and T015.
- US1 needs the foundational phase. It creates the engine, the account, `DriveStore` and the Settings screen used by every later story.
- US2 needs US1 (the engine's upload path).
- US3 needs US2 (download and merge in the engine). T032 to T034 need only T015 and can start right after the foundational phase.
- US4 needs US1 (Settings and the engine). It can run alongside US2 and US3.
- US5 needs US2, for the faults during read and merge.
- Polish comes after all stories. T052 needs the APK from T050 or T051.

## Parallel work

- Foundational: T006, T009, T010, T012 and T016 together, while T003 to T005 are under way.
- US1: T019, T020 and T025 together.
- After the foundational phase: T032 to T034 (merge repairs and properties) alongside US1.
- US4 (T036 to T038) alongside US2 and US3.
- Polish: T046 to T049 together.

## Implementation strategy

1. Foundational: schema 3, stamps, codec, format, merge and state are proven offline. The app is unchanged for the owner.
2. US1 (MVP): connect and upload a compressed copy. This gives a first real backup.
3. US2: restore after a reinstall. The backup is now useful.
4. US3: two phones converge, proven by randomised tests.
5. US4 and US5: control and automatic sync.
6. Commit after each task or small group, and push after each phase so CI runs.
