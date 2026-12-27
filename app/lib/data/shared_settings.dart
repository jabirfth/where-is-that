import 'package:drift/drift.dart';

import 'database.dart';
import 'stamp_clock.dart';

/// Settings shared by every phone on the account, synced with a stamp so
/// that the latest change wins (specs/005-photo-sync/data-model.md,
/// SharedSettings).
class SharedSettingsStore {
  SharedSettingsStore(this._db, this._stamps);

  final AppDatabase _db;
  final StampClock _stamps;

  static const photoBackupKey = 'photoBackup';

  SimpleSelectStatement<$SharedSettingsTable, SharedSetting> _row(String key) =>
      _db.select(_db.sharedSettings)..where((t) => t.key.equals(key));

  /// Whether photos are backed up; off when never set.
  Future<bool> photoBackup() async =>
      (await _row(photoBackupKey).getSingleOrNull())?.value == 'on';

  Stream<bool> watchPhotoBackup() =>
      _row(photoBackupKey)
          .watchSingleOrNull()
          .map((row) => row?.value == 'on')
          .distinct();

  Future<void> setPhotoBackup(bool on) => _db
      .into(_db.sharedSettings)
      .insertOnConflictUpdate(
        SharedSetting(
          key: photoBackupKey,
          value: on ? 'on' : 'off',
          at: _stamps.next(),
        ),
      );
}
