# Tasks: Photo Sync

**Input**: Design documents from `/specs/005-photo-sync/`

**Tests**: required. Constitution VI asks for failing tests before migration and compression code, and an automated test for each acceptance scenario. Where automation is not possible, [quickstart.md](./quickstart.md) holds the written manual check. In each phase, tests are written first and must fail before the code that makes them pass.

**Format**: `[ID] [P?] [Story] Description`. `[P]` means the task can run in parallel with its neighbours (different files, no unfinished dependency).

All paths are relative to the repository root. Run Flutter from `C:\dev\worktools\flutter\bin`, inside `app/`. Interfaces are in [contracts/app-interfaces.md](./contracts/app-interfaces.md), and decisions and package APIs are in [research.md](./research.md). Sync and compression code is written by the main session model (CLAUDE.md); mechanical steps may go to a lighter sub-agent.

Tests that check that originals are unchanged (SC-003) use a real `FilePhotoStore` in a temporary folder: `MemoryPhotoStore` in `app/test/support/fakes.dart` holds no bytes.

## Phase 1: Setup

- [X] T001 Set `version: 0.5.0+5` in `app/pubspec.yaml`, and add `integration_test` (`sdk: flutter`) to its dev dependencies. Run `flutter pub get`, then `dart run tool/check_licenses.dart`.

## Phase 2: Foundational (blocks every story)

- [X] T002 Add schema 4 to `app/lib/data/database.dart`: `Item.photoIsCopy` and the `SharedSettings` table, as in [data-model.md](./data-model.md). Set `schemaVersion` to 4, with no step yet. Run `dart run build_runner build` and `dart run drift_dev make-migrations` to export `app/drift_schemas/app_database/drift_schema_v4.json` and the helpers.
- [X] T003 Write the failing 3 → 4 migration test in `app/test/drift/app_database/migration_test.dart`:
  - `Item.photoIsCopy` is false for every row;
  - `shared_settings` exists and is empty;
  - every other column is unchanged;
  - the foreign-key check is clean.
- [X] T004 Implement `from3To4` in `app/lib/data/database.dart`. Done when T003 passes.
- [X] T005 [P] Write failing tests in `app/test/data/shared_settings_test.dart`, then implement `SharedSettingsStore` in `app/lib/data/shared_settings.dart`:
  - `photoBackup` is off when there is no row;
  - `setPhotoBackup` stamps the change from `StampClock` (data-model.md `SharedSettings.at`);
  - `watchPhotoBackup` emits changes.

  Provide it in `app/lib/data/providers.dart`.
- [X] T006 [P] Write failing tests in `app/test/data/local_settings_test.dart` for the new keys `photoWifiOnly` (default true), `photoProblem` and `photoCloudBytes` (data-model.md, LocalSettings). Implement them in `app/lib/data/local_settings.dart`, with a `PhotoProblem` enum.
- [X] T007 Write failing tests in `app/test/sync/sync_state_test.dart`:
  - `export` puts the shared settings into `Snapshot.settings`;
  - `apply` writes the merged settings and observes their stamps.

  Add to `app/test/sync/two_devices_test.dart`: two phones that change `photoBackup` while offline converge on the later change.
- [X] T008 Implement the export and apply of shared settings in `app/lib/sync/sync_state.dart`. Done when T007 passes.
- [X] T009 [P] Write failing tests in `app/test/sync/photo_codec_test.dart`, then implement `CompressedPhoto` (private constructor) and `PhotoCheck.isUsable` in `app/lib/sync/photo_codec.dart`:
  - a JPEG with the right SHA-256 is usable;
  - a wrong hash, a truncated JPEG and bytes that are not an image are not.
- [X] T010 [P] Write failing tests for the pure size calculation, then implement it in `app/lib/sync/photo_codec.dart`. From the original width and height, it gives the `minWidth`/`minHeight` and the `inSampleSize` to pass to the plugin ([research.md](./research.md), "Compressing a photo"):
  - 4000×3000, 3000×4000, 4000×2250, 1200×900 and 50 MP: longest output side ≤ 1600;
  - small photos are not enlarged;
  - the sample size keeps the short side above its target.

  Then write `NativePhotoCompressor` (header read with `ui.ImageDescriptor`, `keepExif: false`, quality 80), and a `FakeCompressor` in `app/test/support/fakes.dart` that returns a small valid JPEG and records each call.
- [X] T011 [P] Add `Device`, `ChannelDevice` and `FakeDevice` (`app/lib/sync/device.dart`, `app/test/support/fakes.dart`). Add the `com.ilfaitout.whereisthat/device` channel (`isUnmetered`, `freeBytes`) to `app/android/app/src/main/kotlin/com/ilfaitout/whereisthat/MainActivity.kt`, and `ACCESS_NETWORK_STATE` to `app/android/app/src/main/AndroidManifest.xml`. `ChannelDevice` must answer "metered, 0 bytes" when the channel is missing (iOS), so nothing is transferred there.
- [X] T012 Add `CloudPhoto` and the photo methods to `app/lib/sync/cloud_store.dart`. Extend `FakeStore` in `app/test/support/fake_store.dart` to hold photos with their SHA-256 and creation time. Its faults: fail, cut an upload short (nothing stored), return damaged bytes, report a full Drive. It records every photo write.
- [X] T013 Write failing `MockClient` tests in `app/test/sync/drive_store_test.dart`:
  - `writePhoto` creates `photo-<id>.jpg` in `appDataFolder`, with `sha256` and `v` in `appProperties`;
  - `listPhotos` sends `q: name contains 'photo-'`, pages, and reads size, md5, createdTime and `appProperties`;
  - `list` now sends `q: name contains 'state-'`;
  - `readPhoto` and `deletePhoto` work by ID;
  - errors map to `CloudFailure`, as before.
- [X] T014 Implement the photo methods and filtered listings in `app/lib/sync/drive_store.dart`. Done when T013 passes.
- [X] T015 [P] Write failing tests in `app/test/data/photo_store_test.dart`, then add `saveCopy(photoId, bytes)` to `PhotoStore` and `FilePhotoStore` in `app/lib/data/photo_store.dart`:
  - it writes `<photoId>.jpg` and its thumbnail under temporary names and renames them only when both are complete;
  - on failure, no file is left.

  Add `saveCopy` to `MemoryPhotoStore`.

**Checkpoint**: schema 4, shared setting, codec, device, cloud photo methods and local copies are all tested. The app behaves as before.

## Phase 3: User Story 1 - Choose to back up my photos (P1) 🎯 MVP

**Goal**: photo backup is switched on in Settings after a confirmation, and every original is sent compressed, on Wi-Fi only by default.

**Independent Test**: User Story 1 in [spec.md](./spec.md).

- [X] T016 [US1] Write failing tests in `app/test/sync/photo_sync_test.dart`, with `FakeStore`, `FakeDevice`, `FakeCompressor` and a temporary `FilePhotoStore`:
  - US1-1, SC-001: off, 10 syncs, no photo write;
  - US1-3: on and unmetered, every original is sent once, through the compressor;
  - SC-003: original files are byte-for-byte unchanged;
  - FR-006: copies are never sent, and a photo already listed is not sent again;
  - US1-4: metered with Wi-Fi only, nothing is sent and the status says waiting for Wi-Fi;
  - US1-6: a new item is sent at the next run;
  - not connected, or after `stop()`: nothing is sent.
- [X] T017 [US1] Implement the sending part of `PhotoSync` and `PhotoStatus` in `app/lib/sync/photo_sync.dart`: single flight, one photo at a time, with the checks between photos. Done when T016 passes.
- [X] T018 [US1] Write failing tests in `app/test/sync/sync_engine_test.dart`, then wire it in `app/lib/sync/sync_engine.dart`:
  - a successful sync starts `PhotoSync.run` without waiting for it;
  - `syncOnce` returns while a photo upload hangs (FR-007, SC-006);
  - disconnecting stops photo work (FR-019).

  Wire the providers in `app/lib/data/providers.dart`.
- [X] T019 [US1] Write failing tests for `estimateBytes` in `app/test/sync/photo_sync_test.dart`: it compresses at most 3 photos and multiplies the average by the number to send. Then implement it.
- [X] T020 [P] [US1] Write failing widget tests in `app/test/features/settings_photo_test.dart`:
  - US1-5: not connected, the section says to connect cloud backup first and has no switch;
  - US1-2: the switch opens a confirmation with the estimate, compression, every phone, and Wi-Fi only;
  - cancelling leaves it off and sends nothing;
  - confirming turns it on;
  - SC-009: 2 taps from Settings.
- [X] T021 [US1] Add the Photo backup section and its confirmation to `app/lib/features/settings/settings_screen.dart`, with new texts in `app/lib/l10n/app_en.arb`. Done when T020 passes.
- [X] T022 [US1] Add US1-7 to `app/test/sync/photo_two_phones_test.dart` (photo phones need their own harness, `photo_harness.dart`), using `app/test/support/phone.dart` extended with photo sync: phone A switches photo backup on, and at its next sync phone B shows it on and sends its own originals.

**Checkpoint**: the MVP. Photos reach Drive compressed, only after consent.

## Phase 4: User Story 2 - See my photos on my other phone (P1)

**Goal**: a connected phone fetches the missing photos as compressed copies.

**Independent Test**: User Story 2 in [spec.md](./spec.md).

- [X] T023 [US2] Write failing tests in `app/test/sync/photo_sync_test.dart`:
  - US2-1: missing photos in the listing are fetched, newest item first, saved with `saveCopy`, and the row gets `photoFile` and `photoIsCopy = true` without a change to its stamps;
  - US2-2: a photo not yet in the cloud keeps the placeholder;
  - US2-4: fetched photos stay after going offline;
  - FR-012: Wi-Fi only blocks fetching on a metered network;
  - FR-018: fetching stops when free space would drop below 200 MB, with `phoneFull`;
  - FR-011: a damaged cloud copy (MD5 right, SHA-256 wrong or not an image) is discarded, the placeholder kept, and the cloud copy deleted;
  - a transfer error (MD5 wrong) is retried later and the cloud copy is not deleted;
  - FR-003: with photo backup off, nothing is fetched.
- [X] T024 [US2] Implement fetching in `app/lib/sync/photo_sync.dart`, and set `photoFile`/`photoIsCopy` through a small method in `app/lib/data/item_repository.dart`. Done when T023 passes.
- [X] T025 [P] [US2] Write failing tests in `app/test/sync/sync_scheduler_test.dart` for the 30 s tick: it runs while the app is on screen and connected, and stops when paused or disconnected. Then implement it in `app/lib/sync/sync_scheduler.dart`.
- [X] T026 [US2] Add to `app/test/sync/photo_two_phones_test.dart`:
  - US2-1 and SC-004: an item recorded on A, with both phones ticking, shows its photo on B within 2 minutes of simulated time;
  - US2-3: B's copy is the compressed one, and A's original is unchanged.

## Phase 5: User Story 3 - Get my photos back after a reinstall (P2)

**Goal**: a reinstalled phone gets its items first, then the photos, and sends nothing again.

**Independent Test**: User Story 3 in [spec.md](./spec.md).

- [X] T027 [US3] Add tests to `app/test/sync/photo_two_phones_test.dart`, then fix anything they find in `app/lib/sync/photo_sync.dart`:
  - US3-1, FR-016: a new phone on the same cloud has all items after its first sync, before any photo fetch;
  - US3-2: items are usable while photos are still to fetch;
  - US3-3: after all fetches, the new phone has written no photo.

## Phase 6: User Story 4 - Know where my photo backup stands (P2)

**Goal**: Settings shows progress, space, Wi-Fi waiting and problems, and lets the owner switch Wi-Fi only and photo backup off.

**Independent Test**: User Story 4 in [spec.md](./spec.md).

- [X] T028 [P] [US4] Write failing widget tests in `app/test/features/settings_photo_test.dart`:
  - US4-1: the count of photos left to send, then "All photos backed up", the space used, and the Wi-Fi only switch;
  - US4-2: switching Wi-Fi only off lets waiting photos go on a metered network;
  - US4-3: the off confirmation says every phone stops and the photos in Drive are kept. After it, nothing is sent or fetched, and fetched photos stay;
  - US4-5: switching on again sends nothing already in the cloud;
  - US4-4: no screen waits for an upload.
- [X] T029 [US4] Implement the status lines, the Wi-Fi only switch and the off confirmation in `app/lib/features/settings/settings_screen.dart`, with texts in `app/lib/l10n/app_en.arb`. Done when T028 passes.

## Phase 7: User Story 5 - Deleted items do not keep their photo in the cloud (P3)

**Goal**: photos no longer needed are removed from Drive.

**Independent Test**: User Story 5 in [spec.md](./spec.md).

- [X] T030 [US5] Write failing tests in `app/test/sync/photo_sync_test.dart`, following the rules in [data-model.md](./data-model.md), "Needed":
  - US5-1: a photo whose item was deleted more than 24 hours ago, and uploaded more than 24 hours ago, is deleted;
  - US5-2: undo within the window keeps it;
  - a photo whose item was deleted less than 24 hours ago is kept;
  - a photo no record mentions is kept until it is 24 hours old;
  - US5-3: phone B never fetches the photo of a deleted item.
- [X] T031 [US5] Implement the clean-up step in `app/lib/sync/photo_sync.dart`. Done when T030 passes.

## Phase 8: User Story 6 - Problems never cost a photo (P1)

**Goal**: no fault changes local data, and the backup resumes by itself.

**Independent Test**: User Story 6 in [spec.md](./spec.md).

- [X] T032 [US6] Write failing tests in `app/test/sync/photo_faults_test.dart`. After each fault, every local photo file and item row must be unchanged (SC-007), and the backup must complete once the fault is removed:
  - US6-1: an interrupted upload stores nothing and is sent at the next run;
  - US6-2: Drive is full for photos: the state file is still written, the status says Drive full, and photos wait;
  - US6-3: a damaged copy (covered in T023), repeated here across two phones: A sends it again;
  - expired sign-in and no network;
  - US6-5: with uploads failing, an item edit reaches the cloud on the increment 3 schedule.
- [X] T033 [US6] Fix what T032 finds. Show `driveFull` and `signInNeeded` photo problems in the increment 3 home notice, in `app/lib/features/home/sync_notice.dart`, with a widget test in `app/test/features/sync_notice_test.dart`.
- [X] T034 [P] [US6] Add an FR-020 test in `app/test/sync/sync_engine_test.dart`: with photo files present and an unfiltered listing, as an increment 3 phone sees it, the state sync ignores them and converges.

## Phase 9: Polish and checks

- [X] T035 [P] Add `app/integration_test/photo_compress_test.dart`, to run on a phone with `flutter test integration_test`:
  - it writes a 4000×3000 JPEG with camera-like detail, and a 50 MP one;
  - it compresses them with `NativePhotoCompressor`;
  - it checks that the longest side is ≤ 1600, that there is no EXIF, and that each copy is at most one fifth of its original (SC-002).

  Run it on the owner's phone when it is connected, or leave it to the owner's checks.
- [X] T036 [P] Extend `app/test/features/accessibility_test.dart` to the photo backup section and both confirmations: light and dark contrast, the largest text on a small screen with every action reachable, and screen-reader labels.
- [X] T037 [P] Check that the tap-count tests of increments 1 to 3 pass unchanged (SC-010), and that the whole suite passes with no network.
- [X] T038 [P] Update `README.md` (photo backup: what is sent, Wi-Fi only, space, switching it off), the status in `docs/README.md`, and `docs/plans/2026-12-20-where-is-that-plan.md`.
- [X] T039 Run every automatic step of [quickstart.md](./quickstart.md); `make-migrations` must leave no diff. Build the release APK and check version code 5. The only new permission must be `ACCESS_NETWORK_STATE`.
- [X] T040 Commit, push and open a pull request; confirm that every CI check passes, including the iOS build.
- [X] T042 Fix found in the owner's checks (FR-001): switching photo backup on or off syncs at once, and a pending change syncs when the app leaves the screen. Tests in `app/test/sync/sync_scheduler_test.dart` and `app/test/features/settings_photo_test.dart`, seen to fail first.

### Amendment of 2026-12-27: download offer (FR-022, User Story 3 scenarios 4 to 6)

- [X] T043 Write `app/test/sync/photo_offer_test.dart` and see it fail: offer shown after a reinstall with backup off (count and size); accept fetches every photo, sends none, deletes none and leaves backup off; Wi-Fi only and free space respected; `done` once all arrived; decline stores the answer and no photo call follows; a phone with all its photos lists nothing while backup is off.
- [X] T044 Add `photoOffer` to `LocalSettingsStore`, then the offer and fetch-only pass to `PhotoSync` (`PhotoStatus.offer`, `acceptOffer`, `declineOffer`) until T043 passes.
- [X] T045 Write the widget tests and see them fail: home card with count, size, "nothing is sent", accept and decline; Settings shows the download progress and Wi-Fi only while backup is off. Then build `app/lib/features/home/photo_offer.dart`, the Settings lines and the English strings.
- [X] T046 Extend `app/test/features/accessibility_test.dart` to the card: light and dark contrast, largest text, screen-reader labels.
- [X] T047 Add phone check 10 to [quickstart.md](./quickstart.md); run the whole suite and `flutter analyze`; update `docs/README.md`; commit and push.
- [X] T041 **Owner** (passed 2026-12-27): phone checks 1 to 10 of [quickstart.md](./quickstart.md) on two phones, starting by installing over the increment 3 app with real data.

## Dependencies

- Setup (T001) → Foundational (T002-T015) → stories.
- Within the foundational phase:
  - T003 fails before T004, T007 before T008, and T013 before T014.
  - T002 → T003 → T004 → T005 and T006.
  - T012 → T013.
- US1 needs the whole foundational phase. It creates `PhotoSync`, the engine wiring and the Settings section used by every later story.
- US2 needs US1 (the loop and the status). US3 needs US2 (fetching).
- US4 needs US1 and can run alongside US2.
- US5 and US6 need US2.
- Polish comes after all stories. T041 needs the APK from T039 or T040.

## Parallel work

- Foundational: T005, T006, T009, T010, T011 and T015 together, once T004 is done.
- US1: T020 alongside T016 to T019.
- US2: T025 alongside T023 and T024.
- US4 (T028, T029) alongside US2.
- Polish: T035 to T038 together.

## Implementation strategy

1. Foundational: schema 4, shared setting, codec and cloud photo methods are proven offline. The app is unchanged for the owner.
2. US1 (MVP): switch on, and compressed photos reach Drive.
3. US2: photos appear on the second phone. This meets the "done when" of the increment.
4. US3 and US4: reinstall, progress and control.
5. US5 and US6: clean-up and faults.
6. Commit after each task or small group, and push after each phase so CI runs.
