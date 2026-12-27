# Interfaces: Photo Sync

Changes to the [increment 3 interfaces](../../004-cloud-sync/contracts/app-interfaces.md). Only `CloudStore` knows which cloud is used.

## CloudStore (`lib/sync/cloud_store.dart`)

```dart
abstract interface class CloudStore {
  Future<List<CloudFile>> list();                         // state files only
  Future<Uint8List> read(String name);
  Future<void> write(String name, CompressedBlob blob);
  Future<void> delete(String name);

  Future<List<CloudPhoto>> listPhotos();                  // photoId, size, md5, sha256, createdAt
  Future<Uint8List> readPhoto(String photoId);
  Future<void> writePhoto(String photoId, CompressedPhoto photo); // create only
  Future<void> deletePhoto(String photoId);
}
```

- `writePhoto` accepts only a `CompressedPhoto`, so an uncompressed photo cannot be uploaded (FR-004), in the same way as `CompressedBlob` for state files.
- `DriveStore` maps `photoId` to `photo-<photoId>.jpg` and stores `sha256` in `appProperties`.
- `FakeStore` keeps photos in memory. It can fail, cut an upload short (nothing is stored), return damaged bytes, or report a full Drive, and it records every photo write.
- Errors are still only `CloudFailure(kind)`.

## PhotoCodec (`lib/sync/photo_codec.dart`)

```dart
final class CompressedPhoto { /* private constructor: bytes, sha256, width, height */ }

abstract interface class PhotoCompressor {
  Future<CompressedPhoto> compress(File original);   // longest side ≤ 1600, JPEG 80, no EXIF
}

abstract final class PhotoCheck {
  static Future<bool> isUsable(Uint8List bytes, String sha256); // hash and image header
}
```

- `NativePhotoCompressor` uses `flutter_image_compress`. Tests use a fake that returns small JPEG bytes, so the logic runs without a device.

## Device (`lib/sync/device.dart`)

```dart
abstract interface class Device {
  Future<bool> isUnmetered();
  Future<int> freeBytes();
}
```

- `ChannelDevice` calls `com.ilfaitout.whereisthat/device`. Tests use `FakeDevice`.

## SharedSettings (`lib/data/shared_settings.dart`)

```dart
class SharedSettingsStore {
  Future<bool> photoBackup();
  Future<void> setPhotoBackup(bool on);   // stamps the change
  Stream<bool> watchPhotoBackup();
}
```

`SyncState.export` adds the shared settings to the snapshot, and `SyncState.apply` writes the merged ones.

## PhotoSync (`lib/sync/photo_sync.dart`)

```dart
class PhotoSync {
  ValueListenable<PhotoStatus> get status;  // on, toSend, toFetch, cloudBytes, waitingForWifi, problem
  Future<void> run();                       // single flight; never throws; stops between photos
  Future<int> estimateBytes();              // compresses up to 3 photos, × number to send
  void stop();                              // disconnect, setting off
}
```

`run` steps, each of which checks first that photo backup is still on, the phone still connected and the network allowed:
1. List the cloud photos.
2. Send every photo in To send, one at a time.
3. Fetch every photo in To fetch, newest item first, stopping when free space runs low.
4. Delete the cloud photos that are no longer needed ([data-model.md](../data-model.md)).

With photo backup off (FR-022, amendment of 2026-12-27):
- no answer stored and some item lacks its photo: list the cloud photos and publish `PhotoStatus.offer` (count, bytes) when the cloud holds some of them;
- answer `accepted`: step 3 only, then `done` once nothing is left to fetch;
- answer `declined` or `done`: no photo call.

```dart
  Future<void> acceptOffer();   // stores accepted, then runs a pass
  Future<void> declineOffer();  // stores declined; never offered again on this phone
```

`SyncEngine` calls `run` without awaiting it after each successful sync, so a photo transfer never delays the state files (FR-007).

## SyncScheduler (changed)

- New trigger: every 30 s while the app is on screen and connected.

## Settings screen (changed)

- A **Photo backup** section, shown only when cloud backup is connected:
  - a switch, which opens a confirmation stating the estimated space, compression, that the choice applies to every phone, and Wi-Fi only;
  - the number of photos left to send, or "All photos backed up";
  - the space used and the current photo problem;
  - a **Wi-Fi only** switch.
- Switching photo backup off opens a confirmation stating that every phone stops and that the photos in Drive are kept.
