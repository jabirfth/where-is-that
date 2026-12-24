# Research: Cloud Sync

Checked on pub.dev and developers.google.com on 2026-12-24.

## Sign-in and Drive access

- **Decision**: `google_sign_in` 7.2 (BSD-3), `extension_google_sign_in_as_googleapis_auth` 3.0 (BSD-3, needs `google_sign_in` ^7.0), `googleapis` 19.0 (BSD-3, Drive v3), with `http` (BSD-3) as a direct dependency for the client type and for test doubles.
- **Flow**:
  - At start-up, `GoogleSignIn.instance.initialize(serverClientId: <web client ID>)`, then listen to `authenticationEvents`, then call `attemptLightweightAuthentication()`, but only if the phone was connected before.
  - To connect: `authenticate()`, then `authorizationClient.authorizeScopes([drive.appdata])`. This must run from the user's tap.
  - Before each sync: `authorizationForScopes([drive.appdata])`, which is silent. If it returns null, the problem is "sign in again".
  - The access is turned into a Drive client with `authorization.authClient(scopes: …)`.
- **Client IDs**: only the web client ID goes into the code, as `serverClientId`. The Android clients are matched by package name and signing key. See [docs/analysis/2026-12-24-google-cloud-setup.md](../../docs/analysis/2026-12-24-google-cloud-setup.md).
- **Android**: Credential Manager underneath, API 21 or later; the app's minimum is already API 24. No `google-services.json` and no Firebase.
- **iOS**: the packages compile on iOS. The app never calls them there, and Settings says that iPhone backup comes later (increment 7). No iOS client ID is needed yet.
- **Alternatives considered**: calling the Drive REST API by hand over `http`. It saves one package, but we would have to write and maintain request building and upload code. Firebase was rejected: it is an extra service and needs `google-services.json`.

## Where the data lives

- **Decision**: the Drive `appDataFolder`, scope `drive.appdata`. Files are created with `parents: ['appDataFolder']`, listed with `spaces: 'appDataFolder'`, read with `alt=media`, and replaced with `files.update` with new media. The folder is hidden from the user and from other apps, and it cannot be shared or trashed.
- **What deletes the folder**: the Drive guide says it is deleted when the user removes the app from their Drive ("Manage apps → Disconnect from Drive"), and the user can also delete it there. The guide does not say whether revoking the sign-in grant in the Google account deletes it. Therefore:
  - In-app disconnect calls `signOut()`, never `disconnect()` (which revokes the grant), so the cloud copy is kept as the clarification asks.
  - The Settings warning names the action that is documented to delete the folder: removing the app from Google Drive's app list. This is the wording behind FR-016.

## File layout and merge

- **Decision**: one file per device, `state-<deviceId>.json.gz`. Each file holds that device's full merged state, not only its own edits.
  - Each device writes only its own file (FR-010).
  - A reinstalled phone (a new device ID) restores everything by reading all the files. Any one file is enough.
  - Merging is idempotent and does not depend on order, so the files can be read in any order (FR-009).
- **Conflicts**: last writer wins per field, as the clarification asks.
  - Each record holds one value and one stamp per detail: an item's name, place and deletion flag; a place's name, parent and deletion flag.
  - A deleted record stays deleted only if its deletion stamp is later than every detail stamp (FR-008).
  - Equal stamps are decided by comparing the values, so every device makes the same choice.
- **Stamps**: hybrid clock. `stamp = max(now in ms, highest stamp seen + 1)`.
  - A change made after receiving another phone's change always wins, even when this phone's clock is behind.
  - A wrong clock can only change which of two concurrent edits wins (spec assumption).
- **Repairs after merge**, as one pure function of the merged state. Every device gets the same result.
  - An item or place whose container is deleted moves to the nearest live ancestor, or to the top level or "No place" (FR-012).
  - A parent cycle, possible when two phones move places into each other, is broken by sending the place with the latest parent stamp in the cycle to the top level.
  - A repaired detail gets the repaired value and a stamp just past the stamps involved, so it wins over the state it repairs and repeating the repair changes nothing. Strict associativity of a single merge is therefore not promised; convergence of phones that keep syncing is, and is tested.
- **Alternatives considered**:
  - One shared file: needs locking, and two phones would overwrite each other.
  - An append-only change log per device: smaller uploads, but restoring means replaying everything, and the log needs compaction.
  - Last writer wins per record: rejected by the clarification.
  - CRDT libraries: none that suits Dart is maintained.

## Compression

- **Decision**: gzip from `dart:io` (`GZipCodec`, level 6) on canonical JSON, meaning sorted keys and records sorted by ID.
  - Type-enforced: the cloud storage `write` accepts only a `CompressedBlob`, and only the codec can make one, so no code path can upload raw bytes (FR-006).
  - gzip's CRC32 detects damaged files.
- **Expected size**: about 200 bytes of JSON per item, so about 200 KB for 1,000 items, which gzip brings to 30–50 KB. That is well within SC-005's one third.
- **Unchanged data**: the SHA-256 of the uncompressed canonical JSON is kept on the phone. If it matches the last upload, nothing is sent (SC-004). `crypto` (BSD-3) provides SHA-256.
- **Alternatives considered**: `archive`'s pure-Dart gzip (it comes in increment 6 for export) and zstd (no maintained pure-Dart encoder). `dart:io` already works on Android and iOS.

## When sync runs

- **Decision**: only while the app is open (spec assumption).
  - When the app starts, and when it comes back to the foreground.
  - 60 seconds after the last local change. While edits continue, at most 5 minutes after the first one (FR-007, SC-006). Changes are seen through drift's table-update stream.
  - When the owner taps Sync now.
  - One sync at a time. A change made during a sync triggers another one afterwards.
  - A sync that would start within 6 seconds of a deletion waits until the 5-second undo time is over, so an undone deletion never leaves the phone (FR-013).
- **No `workmanager` and no `connectivity_plus`**: there is no background sync yet, and with no network the attempt simply fails. The failure is recorded quietly and retried on the next trigger.

## Placeholders and photo identity

- Items that came from another phone have no photo file. The list and item screen show the existing placeholder (an icon on a tinted background) and stay fully usable.
- The photo ID, the file stem of `photoFile`, is synced as a fixed field now. Increment 4 can then fetch photos without changing the file format.
- `undoDelete` currently treats "photo file present" as "delete not finished", which would fail for placeholder items. A new `purged` flag records instead that a delete is final.

## Risks

- **Testing mode**: while the Google project is in testing mode, access expires after 7 days. This appears as the "sign in again" problem, which the spec covers.
- **Gitleaks**: an OAuth client ID is not a secret, but it could trigger the pre-commit check. If it does, I will ask the owner before allowing it.
- **Old device files**: files left by earlier installs stay in the folder. Each is downloaded once, then skipped while its Drive `md5Checksum` is unchanged. Removing them is left for later.
