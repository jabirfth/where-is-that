import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';

/// Why the last sync did not complete; shown in Settings.
enum SyncProblem {
  offline,
  signInNeeded,
  driveFull,
  damagedFile,
  newerVersion,

  /// The cloud copy is encrypted and this phone lacks the key: nothing is
  /// sent until the owner enters the passphrase or recovery code.
  passphraseNeeded,
  unknown,
}

/// Why photos are not moving; shown in Settings (specs/005-photo-sync/
/// data-model.md, PhotoProblem).
enum PhotoProblem {
  offline,
  waitingForWifi,
  signInNeeded,
  driveFull,
  phoneFull,
  damagedPhoto,
  unknown,
}

/// The owner's answer, on this phone, to the offer to download the photos
/// in the cloud while photo backup is off (specs/005-photo-sync, FR-022).
/// No answer stored means not asked yet.
enum PhotoOfferAnswer {
  /// Downloading; becomes [done] once nothing is left to fetch.
  accepted,
  declined,
  done,
}

/// Device-only state, never synced (specs/004-cloud-sync/data-model.md,
/// LocalSettings).
class LocalSettingsStore {
  LocalSettingsStore(this._db);

  final AppDatabase _db;

  static const _deviceId = 'deviceId';
  static const _account = 'account';
  static const _lastAccount = 'lastAccount';
  static const _lastSyncAt = 'lastSyncAt';
  static const _problem = 'problem';
  static const _offerDismissed = 'offerDismissed';
  static const _uploadedHash = 'uploadedHash';
  static const _seenPrefix = 'seen:';
  static const _photoWifiOnly = 'photoWifiOnly';
  static const _photoProblem = 'photoProblem';
  static const _photoCloudBytes = 'photoCloudBytes';
  static const _photoOffer = 'photoOffer';
  static const _rewriteLeft = 'rewriteLeft';
  static const _pendingEnvelope = 'pendingEnvelope';

  Future<String?> _get(String key) async => (await (_db.select(
    _db.localSettings,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _set(String key, String? value) async {
    if (value == null) {
      await (_db.delete(
        _db.localSettings,
      )..where((t) => t.key.equals(key))).go();
    } else {
      await _db
          .into(_db.localSettings)
          .insertOnConflictUpdate(LocalSetting(key: key, value: value));
    }
  }

  /// This installation's identity, created on first use.
  Future<String> deviceId() => _db.transaction(() async {
    final existing = await _get(_deviceId);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _set(_deviceId, id);
    return id;
  });

  /// The connected Google account, or null when not connected.
  Future<String?> account() => _get(_account);

  /// Connects [email], or disconnects when null. Connecting an account
  /// other than the last one forgets what was read and written, so that
  /// two accounts' copies are never mixed.
  Future<void> setAccount(String? email) => _db.transaction(() async {
    if (email != null && email != await _get(_lastAccount)) {
      await _set(_uploadedHash, null);
      await (_db.delete(
        _db.localSettings,
      )..where((t) => t.key.like('$_seenPrefix%'))).go();
      // Another account's Drive may hold other photos: ask again.
      await _set(_photoOffer, null);
      await _set(_lastAccount, email);
    }
    await _set(_account, email);
  });

  Future<int?> lastSyncAt() async =>
      int.tryParse(await _get(_lastSyncAt) ?? '');

  Future<void> setLastSyncAt(int stamp) => _set(_lastSyncAt, '$stamp');

  Future<SyncProblem?> problem() async {
    final code = await _get(_problem);
    if (code == null) return null;
    return SyncProblem.values.asNameMap()[code] ?? SyncProblem.unknown;
  }

  Future<void> setProblem(SyncProblem? problem) =>
      _set(_problem, problem?.name);

  Future<bool> offerDismissed() async => await _get(_offerDismissed) == 'true';

  Future<void> setOfferDismissed() => _set(_offerDismissed, 'true');

  /// `<form>:<hash>` of the state file last uploaded: the form is the
  /// sealing key identity or `plain`, so that a change of form forces a new
  /// upload. A hash stored by increment 4, without form, reads as plain.
  Future<String?> uploadedHash() async {
    final value = await _get(_uploadedHash);
    if (value == null || value.contains(':')) return value;
    return 'plain:$value';
  }

  @visibleForTesting
  Future<void> setUploadedHashForTest(String raw) => _set(_uploadedHash, raw);

  Future<void> setUploadedHash(String? hash) => _set(_uploadedHash, hash);

  /// The checksum of [fileName] when it was last merged.
  Future<String?> seen(String fileName) => _get('$_seenPrefix$fileName');

  Future<void> setSeen(String fileName, String checksum) =>
      _set('$_seenPrefix$fileName', checksum);

  /// Whether photos wait for an unmetered network; on by default.
  Future<bool> photoWifiOnly() async => await _get(_photoWifiOnly) != 'false';

  Future<void> setPhotoWifiOnly(bool on) => _set(_photoWifiOnly, '$on');

  Future<PhotoProblem?> photoProblem() async {
    final code = await _get(_photoProblem);
    if (code == null) return null;
    return PhotoProblem.values.asNameMap()[code] ?? PhotoProblem.unknown;
  }

  Future<void> setPhotoProblem(PhotoProblem? problem) =>
      _set(_photoProblem, problem?.name);

  /// Space used by photos in the cloud at the last listing.
  Future<int?> photoCloudBytes() async =>
      int.tryParse(await _get(_photoCloudBytes) ?? '');

  Future<void> setPhotoCloudBytes(int bytes) =>
      _set(_photoCloudBytes, '$bytes');

  Future<PhotoOfferAnswer?> photoOffer() async =>
      PhotoOfferAnswer.values.asNameMap()[await _get(_photoOffer)];

  Future<void> setPhotoOffer(PhotoOfferAnswer answer) =>
      _set(_photoOffer, answer.name);

  /// Cloud files out of form at the last sync, for Settings.
  Future<int> rewriteLeft() async =>
      int.tryParse(await _get(_rewriteLeft) ?? '') ?? 0;

  Future<void> setRewriteLeft(int left) =>
      _set(_rewriteLeft, left == 0 ? null : '$left');

  /// The envelope JSON of a key committed offline, written to the cloud at
  /// the next sync. It holds only wrapped keys.
  Future<String?> pendingEnvelope() => _get(_pendingEnvelope);

  Future<void> setPendingEnvelope(String? json) =>
      _set(_pendingEnvelope, json);
}
