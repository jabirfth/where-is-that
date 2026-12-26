# Research: Photo Sync

Checked in the package sources in the pub cache and on pub.dev on 2026-12-26.

## Compressing a photo

- **Decision**: `flutter_image_compress` 2.5 (MIT, already used for thumbnails). Output is JPEG at quality 80, longest side at most 1,600 px, with no EXIF.
- **Size bound**: the plugin scales by `max(1, min(w / minWidth, h / minHeight))` (read in `BitmapCompressExt.kt`). With equal `minWidth` and `minHeight`, it is the *short* side that reaches the target, so a 16:9 photo would keep a long side of 2,844 px. The app therefore reads the photo's size first, from its header only (`ui.ImageDescriptor`), and passes `minWidth = minHeight = 1600 × short / long`.
- **Memory**: a 50 MP photo would decode to about 200 MB. The app passes `inSampleSize`, the largest power of two that keeps the short side above its target, so the plugin decodes a reduced image.
- **Privacy**: `keepExif` stays false, so the cloud copy carries no location or camera data. The photo on the phone keeps its EXIF (FR-005).
- **Rotation**: `autoCorrectionAngle` stays true, so the cloud copy is upright without its EXIF orientation.
- **Expected size**: 200 to 500 KB for a 12 MP phone photo, against 3 to 6 MB for the original. SC-002 asks for at most one fifth; a test checks it on sample photos.
- **Alternatives considered**: the `image` package (MIT, pure Dart). It needs no plugin and runs in an isolate, but it decodes a 12 MP JPEG in several seconds and needs the full image in memory. WebP output: about 25 % smaller, but older viewers and the Drive preview handle JPEG better, and the gain is small next to the resize.

## Where photos live in the cloud

- **Decision**: one file per photo, `photo-<photoId>.jpg`, in the same `appDataFolder` as the state files (FR-001 of increment 3, and the app still sees no other file).
  - The photo ID is fixed when the photo is taken and is already synced with the item. Any phone can tell from the item whether its photo is in the cloud, and no photo is uploaded twice (FR-006).
  - Each file carries, in Drive `appProperties` (private to the app), the SHA-256 of its bytes and a format number. A fetching phone checks the hash and that the file decodes as an image before it uses it (FR-011).
  - Listing: `files.list` with `q: "name contains 'photo-'"` and `fields: files(name, size, md5Checksum, createdTime, appProperties)`, 1,000 per page. The state-file listing gets `q: "name contains 'state-'"`, so a sync of items does not page through thousands of photos.
- **No partial files**: a photo is about 400 KB, so it is sent as one multipart upload. Drive creates the file only once the whole request is received, so an interrupted upload leaves no file, and the next sync sends it again (FR-008). Resumable uploads would only help for files of several MB.
- **Space used**: the sum of the listed photo sizes, plus the state files.
- **Increment 3 phones**: their listing has no filter and pages through the photos, but they read only `state-` files, so they keep working (FR-020). Tested with photo files present in `FakeStore`.
- **Removing access in the Google account**: the owner checked on 2026-12-25 that it keeps the folder: after a reinstall and a new sign-in, the items came back. The photos are in the same folder, so the same holds for them.

## The shared on/off choice

- **Decision**: a shared setting, `photoBackup` = `on` or `off`, with a stamp, carried in the `settings` list that the snapshot format already has (format 1). The merge already keeps the setting with the latest stamp. Schema 4 stores shared settings in their own table, because a stamp travels with each one.
- **Increment 3 phones**: their merge keeps the setting, but their export leaves it out. The newer phones still converge, because each reads every file and keeps the latest stamp.
- "Wi-Fi only" stays in the device-only `LocalSettings` table (clarification Q1).

## Wi-Fi only and free space

- **Decision**: a small platform channel in `MainActivity`, `com.ilfaitout.whereisthat/device`, with two calls:
  - `isUnmetered`: `!ConnectivityManager.isActiveNetworkMetered()`. A metered Wi-Fi network, such as a phone hotspot, then counts as mobile data, which is what the owner means by Wi-Fi only.
  - `freeBytes`: `StatFs(filesDir).availableBytes`.
- **New permission**: `ACCESS_NETWORK_STATE`, a normal permission that Android grants without asking.
- **iOS**: the channel is not implemented. Photo backup is not offered on iOS (increment 7).
- **Alternatives considered**: `connectivity_plus` 7.3 (BSD-3). It reports only the type of network (Wi-Fi or mobile), not whether it is metered. It also adds a Linux dependency (`nm`) and a stream API the app does not need.
- **Margin**: fetching stops when free space would drop below 200 MB (FR-018).

## When photos are sent and fetched

- **Decision**: a `PhotoSync` loop, separate from `SyncEngine`, that runs after each successful sync of the state files and never holds the state sync up (FR-007).
  - It handles one photo at a time: compress, hash, upload. Between photos it checks the setting, the connection and the network type, so it stops at once when any of them changes.
  - Fetches go one at a time. Before each photo, it checks Wi-Fi only and free space. Then it downloads, checks the hash and the decoding, writes the photo and its thumbnail under temporary names, renames them, and records the file in the item row.
- **Order**: uploads first, oldest item first; fetches next, newest item first, so the photos the owner just took on the other phone come first.
- **While the app is open**: the scheduler of increment 3 gets one more trigger, every 30 s while the app is on screen and connected. On a quiet minute that costs one listing, and the hash check skips the rest. It is what makes a photo from phone A appear on phone B within 2 minutes (SC-004): A syncs 60 s after the change and sends the photo just after; B sees it at its next tick.
- **In the background**: the loop goes on while Android keeps the process running, and continues at the next start or return. A background job was rejected for this increment:
  - Google sign-in needs the app's main isolate.
  - A foreground service would show a notification for an occasional backup.
  - The spec accepts a backup that finishes over several sessions.
  - See the note on SC-005 in [plan.md](./plan.md).

## Deleting photos from the cloud

- **Decision**: when photo backup is on, after a sync each phone deletes every cloud photo that is older than 24 hours (Drive `createdTime`) and that is not *needed*. A photo is needed when, in the merged state:
  - a live item has its photo ID, or
  - a deleted item has it and was deleted less than 24 hours ago, so undo on any phone still finds the photo.
- **Why not look for the purged item**: a final-deleted item travels as a bare deletion, without its photo ID (increment 3 data model). Its photo is therefore simply no longer needed, and it goes at the next sync once both 24-hour delays have passed (FR-015: "at a later sync").
- **Why 24 hours on the photo too**: a phone always writes its state file before it sends photos. But another phone may list the photos after reading an older state file. The delay covers that, and the gap between the phone's clock and Drive's clock.
- **Damaged copy**: if the downloaded bytes match Drive's `md5Checksum` but not the stored SHA-256, or do not decode, the cloud copy itself is damaged. The fetching phone deletes it. The phone that holds the original then sees it missing and uploads it again (User Story 6, scenario 3). If the bytes do not match Drive's MD5, the transfer failed, and the photo is fetched again later.
