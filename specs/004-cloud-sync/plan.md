# Implementation Plan: Cloud Sync

**Branch**: `004-cloud-sync` | **Date**: 2026-12-24 | **Spec**: [spec.md](./spec.md)

## Summary

Each phone keeps its full merged state, compressed, in its own file in the hidden Google Drive app folder (`state-<deviceId>.json.gz`). A sync works in five steps:
1. Read the other phones' files that changed since the last sync.
2. Merge them with the local data, one detail at a time: the latest stamp wins, and a deletion wins only if it is later than every detail.
3. Repair the merged result: places whose container was removed, and loops between places.
4. Save the result locally in one transaction.
5. Upload this phone's file, only if its content changed.

Every upload goes through a codec (canonical JSON, then gzip). The cloud interface accepts only the codec's output type, so uncompressed data cannot be uploaded.

Sign-in uses `google_sign_in` 7 with the web client ID, limited to the Drive `appdata` scope. Sync runs only while the app is open: when it starts, when it comes back to the screen, after a short delay following changes, and on Sync now. Sync never blocks the screen.

The rest of the app changes in four ways:
- A new Settings screen.
- A one-time backup offer after the first item.
- A photo placeholder for items that came from another phone.
- Database schema version 3, which adds a stamp for each detail and a device-only key/value table.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**:
- Existing: `drift` 2.36, `flutter_riverpod` 3.5, `uuid` 4.7.
- New: `google_sign_in` 7.2, `extension_google_sign_in_as_googleapis_auth` 3.0, `googleapis` 19.0, `http`, `crypto`. All are BSD-3.
- Compression uses `dart:io` gzip.
- Details in [research.md](./research.md).

**Storage**: SQLite schema version 3 ([data-model.md](./data-model.md)). In the cloud, one gzip file per device in the Drive `appDataFolder`.

**Testing**: `flutter_test`, using:
- `FakeStore` and several simulated devices for randomised merge and engine tests.
- Fault injection: failed, interrupted and damaged reads and writes.
- A migration test generated from the exported version 2 schema.
- `http` `MockClient` for `DriveStore` requests.
- Manual phone checks in [quickstart.md](./quickstart.md).

**Target Platform**: Android 7.0 (API 24) and later. iOS 15 and later, build only: the cloud section is disabled there until increment 7.

**Project Type**: mobile app

**Performance Goals**:
- Restore 1,000 items within 30 s (SC-002).
- Changes reach the cloud within 5 min (SC-006).
- The app stays responsive during a sync of 5,000 items: decoding and merging run in a background isolate (`Isolate.run`).

**Constraints**:
- Works offline, and nothing is sent before consent.
- Every upload is compressed, and nothing is uploaded when nothing changed.
- A sync failure never changes local data.
- Each phone writes only its own file.
- Tap budgets unchanged.

**Scale/Scope**:
- Thousands of items and a few hundred places, on 1 to 3 phones.
- One new screen (Settings), a new `lib/sync/` folder, and small changes to home, the item list, the item screen and the repositories.

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass. Screens still read and write only the local database. Sync runs beside them and never blocks a screen. |
| II. No server | Pass. Data goes only to the owner's own Google Drive. There are no analytics. |
| III. Consent | Pass. Nothing is sent before Connect. Disconnect states its consequence first, and Settings warns that removing the app from Google Drive deletes the cloud copy. Photo sync and encryption are not in this increment. |
| IV. Minimal interaction | Pass. No step is added to adding, finding or moving an item. The offer card can be dismissed and appears once. Connecting from the offer takes at most 4 taps outside Google's own screens. |
| V. Compact by default | Pass. The codec is enforced by the cloud interface's type. Unchanged content, detected by hash, is not uploaded. A placeholder for encryption after compression is kept for increment 5. |
| VI. Test-first | Pass. The codec, merge, repair, engine failure and 2 → 3 migration tests are written and seen to fail before their code. |
| VII. Free and open source | Pass. The new packages are BSD-3, and the licence check runs in CI. Google Play services and the Drive API are the accepted proprietary services. |

Re-checked after the design: no violation. The delivery plan's three screens (Home, Item, Settings) now all exist, along with the Places screen from increment 2.

## Project Structure

### Documentation (this feature)

```text
specs/004-cloud-sync/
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
├── pubspec.yaml                        # + google_sign_in, extension_…_googleapis_auth, googleapis, http, crypto
├── drift_schemas/app_database/         # + drift_schema_v3.json
├── lib/
│   ├── main.dart                       # sign-in initialize, sync engine start
│   ├── data/
│   │   ├── database.dart               # schema 3: per-detail stamps, photoId, purged, LocalSettings
│   │   ├── stamp_clock.dart            # new: hybrid clock
│   │   ├── item_repository.dart        # stamps per detail, purged flag, nullable photo
│   │   ├── place_repository.dart       # stamps per detail
│   │   └── local_settings.dart         # new: device-only key/value
│   ├── sync/                           # new
│   │   ├── cloud_store.dart            # CloudStore, CloudFile, CloudFailure
│   │   ├── drive_store.dart            # Drive appDataFolder
│   │   ├── codec.dart                  # CompressedBlob, canonical JSON + gzip
│   │   ├── snapshot.dart               # file format, format version
│   │   ├── merge.dart                  # merge + repairs, pure
│   │   ├── sync_state.dart             # export / apply on the database
│   │   ├── sync_engine.dart            # syncOnce, status
│   │   ├── sync_scheduler.dart         # triggers, debounce, undo wait
│   │   ├── account.dart                # Account, GoogleAccount, UnsupportedAccount
│   │   └── google_config.dart          # web client ID (not secret)
│   ├── features/
│   │   ├── home/home_screen.dart       # settings button, offer card, problem notice
│   │   ├── home/item_tile.dart         # placeholder when no photo
│   │   ├── item/item_screen.dart       # placeholder when no photo
│   │   └── settings/settings_screen.dart  # new
│   └── l10n/app_en.arb                 # new texts
└── test/
    ├── sync/                           # codec, merge (randomised), engine (FakeStore, faults), drive_store (MockClient), scheduler
    ├── drift/                          # migration 2 → 3
    ├── data/                           # repositories set the right stamps; purged undo
    ├── features/                       # settings, offer, placeholder, accessibility
    └── support/fake_store.dart, fake_account.dart
```

**Structure Decision**: one Flutter app, as before. Everything that knows about the cloud is in `lib/sync/`, and only `drive_store.dart` and `account.dart` know it is Google.

## Order of work

1. Migration to schema 3, then the stamp clock, then the repositories setting stamps for each detail. Test-first, and the app behaves exactly as before.
2. Codec and snapshot format, test-first.
3. Merge and repairs, test-first, with randomised multi-device property tests.
4. `FakeStore`, `SyncState`, then the engine, with fault tests. This proves SC-001, SC-003, SC-004, SC-005 and SC-008 without any network.
5. `DriveStore` and `GoogleAccount`, with `MockClient` tests. Then a first real sync on the phone.
6. Scheduler, Settings screen, offer card, problem notice, placeholder, translations and accessibility.
7. Phone checks from [quickstart.md](./quickstart.md) on two phones. Then update the docs and the delivery plan.

## Complexity Tracking

No constitution violation to justify.
