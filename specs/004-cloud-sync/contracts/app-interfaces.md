# Interfaces: Cloud Sync

Internal Dart interfaces. Only `CloudStore` knows which cloud is used (constitution, technical constraints).

## CloudStore (`lib/sync/cloud_store.dart`)

```dart
abstract interface class CloudStore {
  Future<List<CloudFile>> list();               // name, md5, size
  Future<Uint8List> read(String name);          // compressed bytes as stored
  Future<void> write(String name, CompressedBlob blob); // create or replace
  Future<void> delete(String name);
}
```

- Implementations:
  - `DriveStore` uses the Drive `appDataFolder`.
  - `FakeStore`, used in tests, keeps files in memory. It can be told to fail, cut a write short or return damaged bytes, and it records every write.
- Errors are reported as `CloudFailure(kind)`, with `kind` one of `offline`, `signInNeeded`, `driveFull`, `unknown`. No other exception type comes out.

## Codec (`lib/sync/codec.dart`)

```dart
final class CompressedBlob { /* private constructor: only Codec creates it */ }

abstract final class Codec {
  static CompressedBlob encode(Map<String, Object?> json);   // canonical JSON + gzip
  static Map<String, Object?> decode(Uint8List bytes);       // throws DamagedFile
}
```

A later step for increment 5 (encryption) fits between `encode` and the blob without changing callers.

## SyncState (`lib/sync/sync_state.dart`)

- `Future<Snapshot> export()` reads the local tables into a snapshot.
- `Future<void> apply(Snapshot merged)` writes a merged snapshot in one transaction.
- `Snapshot merge(Iterable<Snapshot>)` is pure, with no I/O.

## SyncEngine (`lib/sync/sync_engine.dart`)

```dart
class SyncEngine {
  Future<SyncResult> syncOnce();   // single flight; never throws
  Stream<SyncStatus> get status;
}
```

`syncOnce` steps:
1. Get access (silently).
2. `list`.
3. `read` and decode every file whose md5 has not been seen, skipping damaged or newer files and recording the problem.
4. Merge them with the local snapshot.
5. `apply`.
6. Export the canonical JSON. If its hash differs from `uploadedHash`, `write` the device file.
7. Save `lastSyncAt`.

A failure at any step leaves local data as it was before that step, because `apply` is a single transaction.

## SyncScheduler (`lib/sync/sync_scheduler.dart`)

Triggers `syncOnce` when the app starts, when it comes back to the foreground, 60 s after the last change (at most 5 min after the first one), and on Sync now. It waits for the undo time after a deletion and does nothing when not connected.

## Account (`lib/sync/account.dart`)

```dart
abstract interface class Account {
  Future<String?> restore();        // silent; email or null
  Future<String?> connect();        // interactive; null when cancelled or refused
  Future<AuthClient?> client();     // silent access for drive.appdata, null = sign in again
  Future<void> signOut();           // keeps the cloud copy
}
```

`GoogleAccount` implements it on Android. On iOS, `UnsupportedAccount` keeps the cloud section disabled.

## Screens

- **Home**:
  - A settings button in the app bar.
  - A one-time backup offer card after the first item is recorded, with the buttons "Back up" and "Not now".
  - A small notice when a problem needs the owner (sign in again, Drive full, update the app).
- **Settings** (new): connection state and account, last sync, problem with its action, Sync now, Connect or Disconnect, the note that photos are not copied, and the warning about removing the app from Google Drive. Disconnect states its consequence before it acts (constitution III).
- **Lists and item screen**: placeholder when `photoFile` is null.
