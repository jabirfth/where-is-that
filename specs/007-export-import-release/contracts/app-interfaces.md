# App Interfaces: Export and Import, Accessibility, Release

Internal interfaces between the new code and the code of increments 1 to 5. The file format is in [data-model.md](../data-model.md).

## lib/backup/ (new, test-first)

```dart
/// Writes and reads the export file, entry by entry. Pure I/O on a
/// RandomAccessFile or Stream; no Flutter, no database.
final class ExportWriter {
  ExportWriter(File target, ExportHeader header, {DataKey? key});
  Future<void> writeData(ExportData data);           // exactly once, first
  Future<void> writePhoto(String id, Uint8List bytes);
  Future<void> finish();                              // End entry, flush, close
  Future<void> abort();                               // close and delete
}

final class ExportReader {
  /// Reads the magic, format and header. Throws NotAnExport, NewerExport,
  /// DamagedExport.
  static Future<ExportReader> open(File file);
  ExportHeader get header;
  /// Derives the file key and checks it against `check`. Throws WrongSecret.
  Future<void> unlock(Passphrase passphrase, Kdf kdf);
  /// The Data entry. Throws DamagedExport.
  Future<ExportData> readData();
  /// Every Photo entry, checked against the Data entry's list, then the End
  /// entry. Throws DamagedExport at the first problem.
  Stream<(String id, Uint8List bytes)> photos();
  Future<void> close();
}

final class ExportHeader { int format; int madeAt; String appVersion;
  PhotoChoice photos; ExportProtection? protection; }
final class ExportData { Snapshot records; List<PhotoInfo> photos; int missingPhotos; }
enum PhotoChoice { compressed, original }

class NotAnExport implements Exception {}
class NewerExport implements Exception { final int format; }
class DamagedExport implements Exception { final String reason; }
```

```dart
/// Makes an export from the local data (US1).
class Exporter {
  Exporter(SyncState state, PhotoStore photos, PhotoCompressor compressor,
      Device device, Directory cache, {Kdf kdf});
  /// Counts and estimated size for the summary; reads only.
  Future<ExportPlan> plan(PhotoChoice choice);
  /// Writes the file; reports progress; cancellable. Returns the finished
  /// file. Throws NotEnoughSpace, ExportCancelled; never leaves a partial
  /// file (FR-007).
  Future<File> run(ExportPlan plan, {String? passphrase,
      void Function(int done, int total)? progress, CancelToken? cancel});
}

/// Reads and applies an export (US2, US6).
class Importer {
  Importer(SyncState state, PhotoStore photos, ItemRepository items,
      SyncEngine engine, Device device, Directory cache, {Kdf kdf});
  /// Pass 1: header and Data entry. Throws as ExportReader.
  Future<ImportPlan> read(File file, {Passphrase? passphrase});
  /// Pass 2, all or nothing (FR-011). Returns what changed. Throws
  /// DamagedExport, NotEnoughSpace; on any throw the phone is unchanged.
  Future<ImportResult> apply(ImportPlan plan,
      {void Function(int done, int total)? progress});
}
```

## Changes to existing code

| File | Change |
|---|---|
| `crypto/seal.dart` | `SealKind.export`, associated data `wit1:export:<name>`. |
| `sync/sync_state.dart` | `exportForFile()`: the snapshot without settings, with deleted items as final deletes. `applyImport(Snapshot merged, Map<String, String> photoFiles)`: one transaction that applies the records and attaches photos to items without one. |
| `sync/sync_engine.dart` | `Future<T> exclusive<T>(Future<T> Function() work)`: waits for a running sync, holds new syncs until `work` ends, then requests one sync. |
| `data/photo_store.dart` | `saveImported(String photoId, File staged, String ext)`: moves a checked file into the store and makes its thumbnail; leaves no file on error. |
| `data/item_repository.dart` | The start-up clean-up also empties `exports/` (files older than a day) and `imports/`. |
| `features/settings/settings_screen.dart` | An "Export and import" section after Encryption, available with or without an account. |

## New screens (`lib/features/backup/`)

| Screen | Contents | Taps |
|---|---|---|
| `export_screen.dart` | Counts, a choice between compressed photos (default) and photos as kept, estimated size, a **Protect with a passphrase** switch (off), the plain-words warning when off, **Make file**. Progress and **Cancel** while running. When done: **Share** and **Save to phone**. | Settings → Export (1) → Make file (2) → Share or Save (3) |
| `import_screen.dart` | After the system file picker: the date, then the contents and, when protected, a passphrase field. The merge note when the phone has data. **Import**, then progress, then the result. | Settings → Import (1) → [pick file] → Import (2) |
| Passphrase for protection | Reuses `PassphraseScreen` of increment 5: two fields, a show toggle, the 12-character rule. A protect-specific intro says the file cannot be opened without the passphrase, and the passphrase cannot be recovered. | |

Every new text goes in `app_en.arb`.

## Platform

- **Share**: `share_plus` (already a dependency) with the finished file as an `XFile`.
- **Save to phone and pick a file**: see research.md, "Saving and picking files".
- **Free space**: the existing `Device.freeBytes()`. An export or import needs its estimated size plus the 50 MB margin of increment 4.

## Release

| File | Content |
|---|---|
| `app/pubspec.yaml` | `0.7.0+7` |
| `.github/workflows/ci.yml` | The Android build job also builds the release App Bundle and keeps it as an artifact, signed with the permanent key. |
| `PRIVACY.md` (repository root) | The privacy statement linked from the Play listing. |
| `docs/release/play-listing.md` | Listing texts, the answers to the Data safety form and the content rating, and the screenshot list. |
| `docs/release/internal-testing.md` | The owner's steps in Play Console: create the app, signing key, internal testing track, testers list, upload, invitation link. |
