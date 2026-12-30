# Tasks: Cloud Encryption

**Input**: Design documents from `/specs/006-cloud-encryption/`

**Tests**: required. Constitution VI asks for failing tests before code that puts data at risk: sealing, envelopes, KDF wiring, mode resolution, the rewrite and the merge with sealed files. In each phase, tests are written first and must fail before the code that makes them pass. Where automation is not possible, [quickstart.md](./quickstart.md) holds the written manual check.

**Format**: `[ID] [P?] [Story] Description`. `[P]` means the task can run in parallel with its neighbours (different files, no unfinished dependency).

All paths are relative to the repository root. Run Flutter from `C:\dev\worktools\flutter\bin`, inside `app/`. Interfaces are in [contracts/app-interfaces.md](./contracts/app-interfaces.md); decisions, packages and test vectors are in [research.md](./research.md); formats and rules are in [data-model.md](./data-model.md). Crypto, sync and encryption code is written by the main session model (CLAUDE.md); mechanical steps may go to a lighter sub-agent.

Field citations use the sections of data-model.md: `SealedFile.*` ("Sealed file"), `KeyEnvelope.*` ("Key envelope"), `OffMarker.*` ("Off marker"), `AccountMode.*` ("Account mode"), `LocalSettings.*` ("Local settings"), `KeyRing.*` ("Secure storage"), `Passphrase.*` and `RecoveryCode.*` ("Validation rules"), and `Rewrite.*` ("Rewrite").

## Phase 1: Setup

- [X] T001 Set `version: 0.6.0+6` in `app/pubspec.yaml` and add `hashlib: 4.2.6`, `cryptography: 2.9.0`, `flutter_secure_storage: 11.2.0` and `share_plus: 13.3.1`. Run `flutter pub get`, then `dart run tool/check_licenses.dart` (BSD-3 or Apache-2.0 only). Create the empty folders `app/lib/crypto/` and `app/test/crypto/`.

## Phase 2: Foundational (blocks every story)

Crypto primitives, typed blobs and the cloud store. At the end of this phase the app behaves exactly as in increment 4: the mode is always `plain`.

- [X] T002 [P] Write failing tests in `app/test/crypto/vectors_test.dart` with the published vectors: NIST AES-256-GCM (McGrew and Viega), Argon2id (RFC 9106) and HKDF-SHA256 (RFC 5869). Then implement `app/lib/crypto/kdf.dart`:
  - a `Kdf` interface with `argon2id(secret, salt, params)` and `hkdf(secret, salt, info)`, backed by `hashlib`;
  - `Argon2Params` with the floor of data-model.md `KeyEnvelope.passphrase.memoryKiB` and `KeyEnvelope.passphrase.iterations` (refuses anything lower) and `KeyEnvelope.passphrase.parallelism`;
  - `KdfProfile.standard` and a fast profile for tests only, injected, never reachable from release code;
  - Argon2id runs through `runApart` in `app/lib/sync/apart.dart`, off the UI isolate.
- [X] T003 [P] Write failing tests in `app/test/crypto/key_ring_test.dart`, then implement `KeyId`, `DataKey` and `KeyRing` in `app/lib/crypto/data_key.dart`:
  - `KeyId` is 16 random bytes, base64url in text (data-model.md `SealedFile.keyId`, `KeyEnvelope.keyId`);
  - `DataKey` is 32 random bytes, never printed by `toString`;
  - `KeyRing` holds several keys, one marked current; `byId`, `add` (becomes current), `drop`, and a JSON form for data-model.md `KeyRing.keyRing`.
- [X] T004 Write failing tests in `app/test/crypto/seal_test.dart`:
  - round trip for each `SealKind` (`state`, `photo`, `off`);
  - layout and size: data-model.md `SealedFile.magic`, `SealedFile.keyId`, `SealedFile.nonce`, `SealedFile.tag`; overhead exactly 48 bytes (SC-006);
  - `isSealed` is false for gzip (`1F 8B`) and JPEG (`FF D8`) bytes; `keyIdOf` is null for them;
  - two seals of the same bytes differ (random nonce);
  - a flipped byte anywhere, a truncated file, a file opened under another kind or another name (data-model.md `SealedFile.associatedData`) throw `DamagedFile`;
  - a key missing from the ring throws `MissingKey(keyId)`, not `DamagedFile`.
- [X] T005 Implement `Seal` and `SealKind` in `app/lib/crypto/seal.dart` with `cryptography`'s `AesGcm.with256bits()`. Done when T004 passes.
- [X] T006 [P] Write failing tests in `app/test/crypto/recovery_code_test.dart`, then implement `app/lib/crypto/secret.dart` (`Secret`, `Passphrase` and `RecoveryCode` share one file, as a sealed class needs): generate, format in groups of 4, parse, per data-model.md `RecoveryCode.bits`, `RecoveryCode.alphabet` and `RecoveryCode.input` (spaces, dashes and case ignored; `O`/`I`/`L` read as `0`/`1`/`1`; a wrong length or character is refused).
- [X] T007 Write failing tests in `app/test/crypto/key_envelope_test.dart`, with the fast KDF profile:
  - `create` returns an envelope, a data key and a recovery code; `unlock` with the passphrase and with the code gives the same key;
  - a wrong passphrase, a wrong code, and a passphrase with another case or Unicode form throw `WrongSecret` (data-model.md `Passphrase.bytes`);
  - `Passphrase` validation per data-model.md `Passphrase.minLength` (11 characters refused with the reason, outer spaces trimmed);
  - `withPassphrase` changes only the passphrase slot; `withNewRecoveryCode` changes only the recovery slot; the old secret then fails; the data key is unchanged;
  - JSON round trip of every field of data-model.md `KeyEnvelope` (`format`, `keyId`, `createdAt`, `passphrase.*`, `recovery.*`); `fromJson` refuses an unknown `format`, a KDF below the floor, and wrong salt, nonce or `wrapped` lengths;
  - the wrapping associated data per data-model.md `KeyEnvelope.wrapped` (a slot moved to the other place fails);
  - the recovery key is derived exactly per data-model.md `KeyEnvelope.recovery.info`: a fixed-input test pins the derived key, and the same code with another `keyId` derives a different key.
- [X] T008 Implement `KeyEnvelope`, `Secret`, `Passphrase` and `WrongSecret` in `app/lib/crypto/key_envelope.dart`. Done when T007 passes.
- [X] T009 [P] Write failing tests in `app/test/crypto/key_vault_test.dart`, then implement `KeyVault` and `SecureKeyVault` in `app/lib/crypto/key_vault.dart` over `flutter_secure_storage` (`resetOnError: false`), under data-model.md `KeyRing.keyRing` (entry keyed by the account email hash):
  - write then read gives the same ring; `clear` removes it; two accounts never share a ring;
  - any read failure or unreadable entry returns an empty ring and deletes nothing.

  Add `FakeKeyVault` (with an injectable read failure) to `app/test/support/fakes.dart`.
- [X] T010 Write `app/integration_test/kdf_speed_test.dart`: one Argon2id unlock with `KdfProfile.standard` takes 0.5 to 2 s. Run it on the owner's phone when connected. If it takes over 2 s, switch `Kdf.argon2id` to `serverpod_argon2` (research.md, "Argon2id parameters"), re-run T002 and record the result in research.md.
- [X] T011 [P] Write failing tests in `app/test/sync/cloud_blob_test.dart`, then add `CloudBlob` to `app/lib/sync/codec.dart` and `CloudPhotoBlob` to `app/lib/sync/photo_codec.dart`:
  - made only from a `CompressedBlob` or a `CompressedPhoto` (private constructors), `plain` or `sealed(key, name)`;
  - reading returns the compressed form: plain bytes as in increment 4, sealed bytes opened with the ring; then the existing gzip or JPEG check runs;
  - `MissingKey` and `DamagedFile` pass through unchanged.
- [X] T012 Change `app/lib/sync/cloud_store.dart` per the contracts: `write(String, CloudBlob)`, `writePhoto(String, CloudPhotoBlob)` creating or replacing in place, `keyId` on `CloudFile` and `CloudPhoto`, and `list()` also returning `keys-*` and `off-*` files with their name parts. Update `FakeStore` in `app/test/support/fake_store.dart`: `keyId` per file, replace in place keeping `createdTime`, every byte ever written kept for the SC-001 scan, and the existing faults. Update the callers in `app/lib/sync/sync_engine.dart` and `app/lib/sync/photo_sync.dart` to make plain blobs only. Done when the whole existing suite passes unchanged.
- [X] T013 Write failing `MockClient` tests in `app/test/sync/drive_store_test.dart`:
  - a sealed write sets `appProperties.k` = `keyId` and no `sha256`; a plain write sets no `k` and keeps `sha256` for photos;
  - `writePhoto` on an existing name sends an update (`PATCH` with upload) to the same file ID;
  - the listing query also matches `keys-` and `off-`, and reads `k`;
  - envelopes and markers are read and deleted by ID; errors map to `CloudFailure` as before.
- [X] T014 Implement T013 in `app/lib/sync/drive_store.dart`. Done when T013 passes.
- [X] T015 [P] Write failing tests in `app/test/data/local_settings_test.dart`, then change `app/lib/data/local_settings.dart`:
  - `SyncProblem.passphraseNeeded` (data-model.md `LocalSettings.problem`);
  - `rewriteLeft`, default 0 (data-model.md `LocalSettings.rewriteLeft`);
  - `uploadedHash` stored with its form prefix (data-model.md `LocalSettings.uploadedHash`); a value from increment 4 without prefix reads as `plain`;
  - `pendingEnvelope`, empty by default, set and cleared (data-model.md `LocalSettings.pendingEnvelope`).
- [X] T016 Extend `app/test/support/phone.dart` so each simulated phone gets a `FakeKeyVault` and the fast KDF profile, and can be "reinstalled" (empty database and vault, same account). The `Encryption` instance is wired in T018, once it exists.

## Phase 3: User Story 1 - Encrypt my cloud copy (P1) 🎯 MVP

**Goal**: one phone switches encryption on; every state file and photo in Drive becomes sealed, and nothing plain is written afterwards.

**Independent test**: with 20 items and photo backup on, switch on; every file in `FakeStore` is sealed, a byte scan finds no known name, and local items and photos are unchanged.

- [X] T017 [US1] Write failing tests in `app/test/sync/encryption_test.dart`:
  - `resolve` gives each row of data-model.md `AccountMode` (`plain`, `sealed(K)`, `locked(K)`). The key is chosen by the latest data-model.md `KeyEnvelope.createdAt`, then the highest file-name revision;
  - `prepare` refuses a weak passphrase with the reason and writes nothing to the store or the vault;
  - `commit` writes the envelope, then adds the key to the ring as current, then calls `syncNow`;
  - `commit` while the store is offline succeeds: the envelope goes to `pendingEnvelope` (data-model.md `LocalSettings.pendingEnvelope`), the key goes into the ring, and the store is unchanged;
  - `flushPending` at the next sync writes it, then clears it; on a failed write it stays, and the next sync retries;
  - a phone that holds a key but whose envelope is not yet in Drive never resolves `plain` and never writes plain files before the flush;
  - dropping a `PendingKey` without `commit` leaves the store and the vault unchanged (US1-6).
- [X] T018 [US1] Implement `Encryption`, `EncryptionStatus`, `AccountMode`, `PendingKey`, `resolve`, `prepare`, `commit` and `flushPending` in `app/lib/sync/encryption.dart`. Provide it in `app/lib/data/providers.dart`, and wire it into each phone in `app/test/support/phone.dart`. Done when T017 passes.
- [X] T019 [US1] Write failing tests in `app/test/sync/encryption_sync_test.dart`, on two phones in `FakeStore`, per data-model.md `Rewrite.stateFiles`, `Rewrite.envelopes` and `Rewrite.keyRing`:
  - the engine calls `flushPending` before listing;
  - after a sync that leaves `rewriteLeft` at 0, a non-current key that no listed file, envelope or marker uses is dropped from the ring; a key still named by one file is kept;
  - in `sealed(K)` the own state file is written sealed even when its content hash is unchanged (form prefix of `uploadedHash`);
  - the own file is written again when missing from the listing;
  - another phone's plain state file is read, merged, then deleted;
  - a state file sealed with a key not in the ring is skipped: not merged, not reported as `damagedFile`, and the sync goes on with the other files (contracts, "SyncEngine" step 3); being out of form, it is then deleted like any stale file (data-model.md `Rewrite.stateFiles`);
  - envelopes and markers of other keys are deleted;
  - `rewriteLeft` counts the files still out of form;
  - after the rewrite, a sync with no change uploads nothing (FR-015);
  - 1,000 items: the state rewrite ends within 1 minute (SC-005), and each sealed file is at most 1% or 64 bytes larger than its plain form (SC-006).
- [X] T020 [US1] Change `app/lib/sync/sync_engine.dart`: `flushPending`, list, `Encryption.resolve`, open sealed files with the ring, write the own file in the current form, delete out-of-form files of other phones, update `rewriteLeft`, drop unused keys. Done when T019 passes and the increment 3 and 4 sync tests still pass.
- [X] T021 [US1] Write failing tests in `app/test/sync/photo_encryption_test.dart`, per data-model.md `Rewrite.photos`:
  - in `sealed(K)` a new photo is compressed, then sealed, with no `sha256` property;
  - plain photos are rewritten in place, one at a time, after sends and fetches, keeping `createdTime`, under the Wi-Fi only choice; `PhotoStatus.toRewrite` counts them;
  - on mobile data with Wi-Fi only on, state files are rewritten and photos wait, and the status says so;
  - with photo backup off, photos already in Drive are still rewritten;
  - a photo sealed with a key not in the ring is not fetched, not rewritten, not deleted and not counted as damaged.
- [X] T022 [US1] Change `app/lib/sync/photo_sync.dart` to seal on send, open on fetch, and rewrite in place. Done when T021 passes and the increment 4 photo tests still pass.
- [X] T023 [P] [US1] Write `app/test/sync/upload_scan_test.dart` (SC-001, FR-013): 20 items with known names, notes and places, photos with a known marker; switch on and finish the rewrite. Then, with encryption on, record new items with new known names, rename one, move one, delete one, add a photo, and sync again (US1-5). Scan every byte ever written to `FakeStore`, envelopes included, and every vault entry. No name, note, place, marker, passphrase or recovery code appears, plain or gzip-inflated. Every state file and photo left is sealed (SC-001).
- [X] T024 [US1] Write failing widget tests in `app/test/features/encryption_setup_test.dart`:
  - without cloud backup, the switch is disabled with "connect cloud backup first" (US1-1);
  - with `UnsupportedAccount` (iOS, `app/lib/data/providers.dart`), the section is not shown at all (plan: encryption comes to iOS in increment 7);
  - passphrase twice with a show toggle; a weak or mismatched entry shows the reason (US1-2);
  - the recovery code screen shows the groups, the warning text, **Share** (calls `share_plus`), and **Turn on** enabled only after the "I have saved it" tick (US1-3, FR-016);
  - back or cancel at each step leaves encryption off and the store untouched (US1-6);
  - "Encrypting: N files left" and "Some photos wait for Wi-Fi" (FR-012).
- [X] T025 [US1] Build `app/lib/features/settings/encryption_section.dart`, `app/lib/features/encryption/passphrase_screen.dart` and `app/lib/features/encryption/recovery_code_screen.dart`; add the section under Photo backup in `app/lib/features/settings/settings_screen.dart`; add every string to `app/lib/l10n/app_en.arb`. Done when T024 passes.

## Phase 4: User Story 2 - My other phone joins with the passphrase (P1)

**Goal**: a phone without the key stops sending, keeps working offline, and syncs again once the passphrase or code is entered.

**Independent test**: phones A and B in sync; switch on from A; B is locked and works offline; after the passphrase, each sees the other's changes.

- [X] T026 [US2] Write failing tests in `app/test/sync/encryption_two_phones_test.dart`:
  - B in `locked(K)`: `SyncProblem.passphraseNeeded`, nothing written or deleted, photo pass skipped, local edits kept (US2-1);
  - B records, moves, renames and searches items while locked (US2-4);
  - `unlock` with the passphrase, and on a third phone with the code: B gets A's changes, A gets B's, and later syncs and a restart of B never ask again (US2-2, SC-008);
  - a wrong secret throws `WrongSecret` and changes neither the store, the vault nor local data (US2-3, FR-007).
- [X] T027 [US2] Implement the locked path in `app/lib/sync/sync_engine.dart` and `Encryption.unlock` in `app/lib/sync/encryption.dart`. Done when T026 passes.
- [X] T028 [US2] Write failing widget tests in `app/test/features/unlock_screen_test.dart` (the notice cases included): the notice "Enter your passphrase to keep syncing" opens the unlock screen in one tap; one field accepts a passphrase or a code, with a show toggle; a wrong entry shows "This passphrase or code does not open your backup". In Settings, a locked phone shows encryption as on (US2-1) and "Your passphrase is needed on this phone". On a phone that was just connected to an encrypted backup, the notice and the unlock screen say "Your backup is encrypted" before asking (US3-1).
- [X] T029 [US2] Build `app/lib/features/encryption/unlock_screen.dart`, the `passphraseNeeded` case in `app/lib/features/home/sync_notice.dart` (with the "backup is encrypted" wording when nothing has been restored yet), the on and locked lines in `app/lib/features/settings/encryption_section.dart`, and the strings. Done when T028 passes.

## Phase 5: User Story 3 - Get everything back on a new phone (P1)

**Goal**: a reinstalled or new phone restores everything with the passphrase or recovery code, or starts over when the owner has neither.

**Independent test**: 50 encrypted items with photos; a reinstalled phone with the recovery code gets all 50 back with places, then photos.

- [X] T030 [US3] Write failing tests in `app/test/sync/encryption_new_phone_test.dart`:
  - a reinstalled phone is `locked` before restoring anything (US3-1);
  - with the recovery code, 50 items and their places come back first, then photos (US3-2, SC-002);
  - leaving the question unanswered keeps the phone offline-capable and changes nothing in the store (US3-4);
  - disconnecting clears the ring; connecting another account never uses the first account's key (edge cases).
- [X] T031 [US3] Clear the vault on disconnect and account change in `app/lib/sync/sync_engine.dart` (`disconnect` calls `Encryption.forget`; the vault is keyed by account); make the photo fetch wait for the state restore when the phone was just unlocked. Done when T030 passes.
- [X] T032 [US3] Write failing tests for start over (FR-009, US3-3) in `app/test/sync/encryption_start_over_test.dart`: `startOver` then `commit` writes the envelope of K2 and deletes every K file, including photos sealed with K; the other phone becomes `locked(K2)` and, once unlocked, sends its items again; offline, the `commit` of `startOver` throws the offline failure and deletes nothing.
- [X] T033 [US3] Implement `Encryption.startOver` in `app/lib/sync/encryption.dart`, and **I have neither** in `app/lib/features/encryption/unlock_screen.dart`: the warning that the old copy is lost for good, then the passphrase and recovery code screens. Add its widget test to `app/test/features/unlock_screen_test.dart`. Done when T032 passes.

## Phase 6: User Story 6 - Problems never cost data (P1)

**Goal**: any cut, full Drive, damaged file or vault failure leaves local data intact and every file readable with the key, and the rewrite resumes.

**Independent test**: cut the network after 10 of 50 photos, restart the app, sync on Wi-Fi; the rewrite completes and a new phone restores everything.

- [X] T034 [US6] Write failing tests in `app/test/sync/encryption_faults_test.dart`:
  - network cut mid-rewrite, in both directions (an app restart is the same case: the rewrite keeps no state of its own and is worked out from the listing at each sync): at each step a new phone with the key reads every file, and the next sync finishes the rewrite (US6-1, US6-2);
  - Drive full mid-rewrite: the rewrite stops, `driveFull` is reported, files already written stay readable;
  - a damaged sealed state file is reported as `damagedFile` and never merged; a damaged sealed photo as `damagedPhoto` and never shown (US6-3, data-model.md "Validation rules");
  - an older sealed copy put back in place of a newer one undoes nothing (edge case);
  - a vault read failure makes the phone `locked` and wipes nothing;
  - no local item, place or photo changes in any of these (SC-007).
- [X] T035 [US6] Fix what T034 reveals in `app/lib/sync/sync_engine.dart`, `app/lib/sync/photo_sync.dart` and `app/lib/sync/encryption.dart`, and show the problems in `app/lib/features/settings/encryption_section.dart`. Done when T034 passes.

## Phase 7: User Story 4 - Change the passphrase or get a new recovery code (P2)

**Goal**: the owner replaces the passphrase or the recovery code; other phones keep syncing.

**Independent test**: change the passphrase on A; a reinstalled phone refuses the old one and accepts the new one; B never asks.

- [X] T036 [US4] Write failing tests in `app/test/sync/encryption_change_test.dart`:
  - `changePassphrase` accepts the current passphrase or the code and refuses a wrong one. It writes a new envelope revision with a later file-name stamp and the same data-model.md `KeyEnvelope.createdAt`, then deletes the older revision;
  - offline, `changePassphrase` and `newRecoveryCode` throw the offline failure and change nothing;
  - `newRecoveryCode` requires the passphrase (the code is refused) and returns the new code;
  - on a reinstalled phone the old secret fails and the new one works; B keeps syncing without asking (US4-3);
  - a cut between the write and the delete leaves both envelopes opening the same key.
- [X] T037 [US4] Implement `changePassphrase` and `newRecoveryCode` in `app/lib/sync/encryption.dart`. Done when T036 passes.
- [X] T038 [US4] Write failing widget tests in `app/test/features/encryption_change_test.dart`, then add **Change passphrase** and **New recovery code** to `app/lib/features/settings/encryption_section.dart`, reusing the passphrase and recovery code screens, with the help text on what revocation does not cover (research.md, "Revoking"), and the strings.

## Phase 8: User Story 5 - Switch encryption off (P2)

**Goal**: switching off returns the cloud to plain compressed files that increment 4 reads; the other phones follow without asking.

**Independent test**: with two phones and photos, switch off on A; every file is plain and opens with the increment 4 codec; B shows off.

- [X] T039 [US5] Write failing tests in `app/test/sync/encryption_off_test.dart`:
  - `switchOff` requires the passphrase or code and writes `off-K` sealed with K (data-model.md `OffMarker.keyId`, `OffMarker.offAt`);
  - every phone holding K resolves `plain`, rewrites its files plain, and B follows without asking (US5-3);
  - once no sealed file is left, every envelope revision of K is deleted and `off-K` stays. Every state file and photo then opens with the increment 4 `Codec` and `PhotoCheck` (SC-003);
  - an off marker that is plain, sealed with another key, or whose `offAt` is not later than the envelope's `createdAt` is ignored;
  - a passphrase change on phone C, written after A switched off (a new revision with the same `createdAt`), does not cancel the switch-off: every phone stays `plain`, and the late revision is deleted;
  - offline, `switchOff` throws the offline failure and changes nothing;
  - switching off then on again makes a new key and code, and every other phone asks once; the old `off-K` is deleted;
  - two phones switching on while offline (via `pendingEnvelope`): the later `createdAt` wins on both, and the loser asks for the winner's passphrase. Its own passphrase is never used, and none of its pending-key files remain (edge case).
- [X] T040 [US5] Implement `switchOff` and the `plain` rewrite in `app/lib/sync/encryption.dart`, `app/lib/sync/sync_engine.dart` and `app/lib/sync/photo_sync.dart`. Done when T039 passes.
- [X] T041 [US5] Write failing widget tests in `app/test/features/encryption_off_test.dart`, then build the switch-off confirmation in `app/lib/features/settings/encryption_section.dart`: it states that the cloud copy will no longer be protected and that every phone is concerned, asks for the passphrase or code, then shows "Decrypting: N files left".

## Phase 9: Polish and cross-cutting

- [X] T042 [P] Extend `app/test/features/accessibility_test.dart` to the encryption section and the passphrase, recovery code and unlock screens: light and dark contrast, the largest text on a small screen with every action reachable, screen-reader labels (FR-017).
- [X] T043 [P] Check that the tap-count tests of increments 1 and 2 pass unchanged (SC-009), that the whole suite passes with no network, and that no `print` or log call receives a passphrase, code or key (grep `app/lib/`).
- [X] T044 [P] Update `README.md` (encryption: what it protects, passphrase and recovery code, what losing both means, switching off), the status in `docs/README.md`, and `docs/plans/2026-12-20-where-is-that-plan.md`.
- [X] T045 Run every automatic step of [quickstart.md](./quickstart.md). Done 2026-12-29 on the PC: analyze, the whole suite, and the release APK (version code 6; permissions INTERNET, ACCESS_NETWORK_STATE and the AndroidX receiver permission, none new). No phone was connected: T010 moves to the owner checks (T047). Build the release APK and check version code 6 and that no new Android permission was added.
- [X] T046 Commit, push and open a pull request; confirm that every CI check passes, including the iOS build.
- [X] T047 **Owner**: phone checks 1 to 9 of [quickstart.md](./quickstart.md) on two phones, including the 2-minute timing of SC-004.

## Dependencies

- Setup (T001) → Foundational (T002-T016) → stories.
- Within the foundational phase:
  - T002 and T003 first; T004 fails before T005; T007 before T008; T013 before T014.
  - T003 → T004 → T005; T002, T003, T006 → T007 → T008; T003 → T009.
  - T005 → T011 → T012 → T013 → T014.
  - T010 needs T002 and a phone; it can run any time before T045.
  - T016 needs T008, T009 and T012.
- US1 needs the whole foundational phase. It creates `Encryption`, the engine and photo wiring, and the Settings section used by every later story.
- US2 needs US1. US3 needs US2 (unlock). US6 needs US1 and is best done after US2.
- US4 needs US2. US5 needs US1 and US2; its two-phones-offline test also needs US3's locked handling.
- Polish comes after all stories. T047 needs the APK from T045 or T046.

## Parallel work

- Foundational: T002, T003 and T006 together; then T009 and T011 alongside T007-T008; T015 at any time.
- US1: T023 alongside T024-T025, once T022 is done.
- US2: T028 alongside T026-T027.
- US4 (T036-T038) alongside US6 (T034-T035) once US2 is done.
- Polish: T042 to T044 together.

## Implementation strategy

1. Foundational: crypto proven by published vectors, typed blobs and the cloud store changes, with the app unchanged for the owner (mode always `plain`).
2. US1 (MVP): one phone switches on and the cloud becomes unreadable without the key.
3. US2 and US3: other phones and reinstalls get in with the passphrase or code. This meets "the recovery code works on a new phone".
4. US6: fault tests before any release with encryption.
5. US4 and US5: change secrets and switch off. This meets "switching off returns to plain compressed files".
6. Commit after each task or small group, and push after each phase so CI runs.
