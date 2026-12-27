# Implementation Plan: Photo Sync

**Branch**: `005-photo-sync` | **Date**: 2026-12-26 | **Spec**: [spec.md](./spec.md)

## Summary

Photos go to the same hidden Drive folder as the state files, one file per photo: `photo-<photoId>.jpg`. The photo ID is fixed when the photo is taken and already travels with the item, so any phone can tell which photos are in the cloud and none is uploaded twice.

- **Compression**: on the phone, each photo is resized to at most 1,600 px on its longest side and re-encoded as JPEG 80 without EXIF. The cloud interface accepts only the compressor's output type, so no photo can be uploaded uncompressed. The photo on the phone is never touched.
- **Shared choice**: photo backup is a shared setting with a stamp, carried in the `settings` list that the snapshot format already has. Switching it on any phone switches every phone at its next sync. Wi-Fi only stays a choice of each phone.
- **Transfers**: a `PhotoSync` loop, separate from the state sync, runs after each sync and never delays it. It handles one photo at a time:
  1. sends the originals that are not in the cloud;
  2. fetches the missing photos (newest first) as compressed copies, checking each against its SHA-256 and its image header;
  3. deletes the cloud photos no item needs any more, after 24 hours.
- **Device checks**: a small platform channel reports whether the network is unmetered and how much space is free.
- **Schedule**: the scheduler gets a 30-second tick while the app is on screen, so a new photo reaches the other phone within 2 minutes.
- **Database**: schema version 4 adds `photoIsCopy` to items and a `SharedSettings` table.

## Technical Context

**Language/Version**: Dart 3.14.3, Flutter 3.50.3

**Primary Dependencies**:
- Existing: `flutter_image_compress` 2.5 (MIT) for compression, `googleapis` 19 (Drive v3, BSD-3), `crypto` (BSD-3) for SHA-256, `drift` 2.36.
- New: `integration_test`, from the Flutter SDK and for tests only, to check the real compressor on a phone. No other new package.
- Details in [research.md](./research.md).

**Storage**: SQLite schema version 4 ([data-model.md](./data-model.md)). In the cloud, `photo-<photoId>.jpg` files next to the state files in `appDataFolder`.

**Testing**: `flutter_test`, using:
- `FakeStore` extended with photos and faults, `FakeDevice` and a fake compressor.
- Multi-phone tests built on the increment 3 `Phone` helper.
- A 3 → 4 migration test.
- `MockClient` for the `DriveStore` photo requests.
- One on-device integration test for the real compressor, and manual phone checks in [quickstart.md](./quickstart.md).

**Target Platform**: Android 7.0 (API 24) and later. iOS builds only: photo backup is not offered there.

**Project Type**: mobile app

**Performance Goals**:
- A photo reaches the other phone within 2 minutes, with both apps open on Wi-Fi (SC-004).
- 200 photos are sent within 15 minutes of app time on home Wi-Fi (SC-005).
- The screen never waits on a transfer: compression runs in the plugin's native thread, and hashing in `runApart`.

**Constraints**:
- Off by default, with consent first.
- Compressed only.
- Originals untouched.
- No photo sent twice.
- The state sync is never delayed.
- No error changes local data.
- Tap budgets unchanged.

**Scale/Scope**:
- Up to a few thousand photos, on 1 to 3 phones.
- One new Settings section, a new `photo_sync` part in `lib/sync/`, a Kotlin channel in `MainActivity`, and schema 4.

## Note on SC-005

Photos are sent while the app process runs: on screen, and in the background for as long as Android keeps the process. Sending continues at the next opening. Recent Android versions freeze background apps within seconds, so the owner agreed on 2026-12-26 to change SC-005 to "within 15 minutes of the app being open, possibly over several sessions". A real background job (WorkManager, or a foreground service with a notification) is left for later, because Google sign-in needs the app's main isolate.

## Constitution Check

| Principle | Result |
|---|---|
| I. Local-first | Pass. Screens read only the local database. A fetched photo is shown once it is written locally; the placeholder stays until then. |
| II. No server | Pass. Photos go only to the owner's own Drive folder. |
| III. Consent | Pass. Photo backup is a separate choice, off by default. It is offered only once cloud backup is connected, and its confirmation states the space, that every phone is affected, and Wi-Fi only. Switching it off states the consequence first. |
| IV. Minimal interaction | Pass. Switching it on takes 2 taps from Settings, including the confirmation. Adding, finding and moving an item are unchanged. |
| V. Compact by default | Pass. Every photo is compressed on the phone, and the type of `writePhoto` enforces it. A photo already in the cloud is never sent again. Encryption, in increment 5, will sit between compression and upload. |
| VI. Test-first | Pass. The migration, compression bound, photo transfer logic, fault tests and shared setting merge are written and seen to fail before their code. |
| VII. Free and open source | Pass. There is no new package apart from `integration_test`, which is part of the Flutter SDK. The new permission, `ACCESS_NETWORK_STATE`, is a normal Android permission. |

Re-checked after the design: no violation.

## Project Structure

### Documentation (this feature)

```text
specs/005-photo-sync/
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
├── pubspec.yaml                          # version 0.5.0+5; dev: integration_test
├── android/app/src/main/
│   ├── AndroidManifest.xml               # + ACCESS_NETWORK_STATE
│   └── kotlin/…/MainActivity.kt          # device channel: isUnmetered, freeBytes
├── drift_schemas/app_database/           # + drift_schema_v4.json
├── lib/
│   ├── data/
│   │   ├── database.dart                 # schema 4: Items.photoIsCopy, SharedSettings
│   │   ├── shared_settings.dart          # new: photoBackup with stamp
│   │   ├── local_settings.dart           # + photoWifiOnly, photoProblem, photoCloudBytes
│   │   └── photo_store.dart              # + saveCopy(photoId, bytes): photo and thumbnail
│   ├── sync/
│   │   ├── cloud_store.dart              # + CloudPhoto, listPhotos, readPhoto, writePhoto, deletePhoto
│   │   ├── drive_store.dart              # photo files, appProperties, filtered listings
│   │   ├── photo_codec.dart              # new: CompressedPhoto, PhotoCompressor, PhotoCheck
│   │   ├── device.dart                   # new: Device, ChannelDevice
│   │   ├── photo_sync.dart               # new: send, fetch, clean up, status, estimate
│   │   ├── sync_state.dart               # export/apply shared settings
│   │   ├── sync_engine.dart              # starts PhotoSync after a sync; stops it on disconnect
│   │   └── sync_scheduler.dart           # + 30 s tick while on screen
│   ├── features/settings/settings_screen.dart   # Photo backup section, two confirmations
│   └── l10n/app_en.arb
├── integration_test/photo_compress_test.dart     # real compressor on a phone
└── test/
    ├── sync/      # photo_codec, photo_sync (FakeStore, faults), two_devices photos, drive_store photos, shared setting merge
    ├── drift/     # migration 3 → 4
    ├── data/      # shared_settings, photo_store saveCopy
    ├── features/  # settings photo section, accessibility
    └── support/   # FakeStore photos, FakeDevice, FakeCompressor
```

**Structure Decision**: one Flutter app, as before. Only `drive_store.dart` knows the photos are in Google Drive, and only `device.dart` and `MainActivity.kt` know about Android.

## Order of work

1. Migration to schema 4, then `SharedSettingsStore` and the export and apply of shared settings, test-first. The app behaves as before.
2. `CompressedPhoto`, `PhotoCheck` and the compressor's size calculation, test-first. Then the on-device compressor test.
3. `CloudStore` photo methods in `FakeStore`, then `PhotoSync`, test-first:
   - off means nothing is sent;
   - send, fetch and clean up;
   - Wi-Fi only and free space;
   - faults;
   - the state sync is not delayed.
   This proves SC-001, SC-003, SC-006 and SC-007 without a network.
4. `DriveStore` photo methods with `MockClient` tests, the device channel, then a first real photo sync on the phone.
5. Scheduler tick, the Settings section and its confirmations, translations, accessibility.
6. Phone checks from [quickstart.md](./quickstart.md) on two phones. Then update the docs and the delivery plan.

## Amendment of 2026-12-27: download offer (FR-022)

Approved by the user on 2026-12-27, after the phone checks.

- **Answer per phone**: a local setting `photoOffer` holds the owner's answer: none, `accepted`, `declined` or `done`. It is never synced: each phone is asked once.
- **When the offer appears**: in a photo pass with photo backup off and the phone connected, when no answer is stored and some live item has a photo identity but no photo file. Only then is the cloud listed, so a phone that has all its photos makes no photo call while backup is off (SC-001 still holds). If the listing holds photos for those items, `PhotoStatus.offer` gives their number and size.
- **Accepted**: the photo pass with backup off only fetches: it never sends and never cleans up, and the Wi-Fi only, free space and damage rules of fetching still apply. When a pass with nothing left to fetch ends, the answer becomes `done` and the passes go back to making no photo call. Before each photo, fetching checks that photo backup is on or the answer is `accepted`. Sending and clean-up still check that photo backup is on.
- **Declined**: stored, the offer disappears, nothing is listed again while backup is off.
- **Where**: a card on the home screen, built like the backup offer of increment 3. It never blocks the screen. While the download runs, the Settings photo section shows the photos left and the Wi-Fi only switch, and photo backup stays off.
- **Constitution**: consent holds. Nothing is downloaded without the owner's yes, nothing is uploaded, and the card says so.

## Complexity Tracking

No constitution violation to justify.
