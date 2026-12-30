import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../crypto/data_key.dart';
import '../crypto/seal.dart';
import '../data/database.dart';
import '../data/item_repository.dart';
import '../data/local_settings.dart';
import '../data/photo_store.dart';
import '../data/shared_settings.dart';
import 'account.dart';
import 'cloud_store.dart';
import 'device.dart';
import 'encryption.dart';
import 'photo_codec.dart';

/// Where photo backup stands, for Settings.
@immutable
class PhotoStatus {
  const PhotoStatus({
    this.on = false,
    this.toSend,
    this.toFetch,
    this.cloudBytes,
    this.waitingForWifi = false,
    this.problem,
    this.running = false,
    this.offer,
    this.downloading = false,
    this.toRewrite = 0,
  });

  /// Photos in the cloud still in the old form after encryption was
  /// switched on or off (specs/006-cloud-encryption).
  final int toRewrite;

  /// Photo backup is switched on for the account.
  final bool on;

  /// With photo backup off, the photos in the cloud that this phone lacks,
  /// while the owner has not answered the offer to download them (FR-022).
  final PhotoOffer? offer;

  /// With photo backup off, the owner accepted that offer and the photos
  /// are being fetched; nothing is sent.
  final bool downloading;

  /// Photos of this phone not yet in the cloud; null before the first
  /// listing.
  final int? toSend;

  /// Photos in the cloud that this phone has not fetched yet.
  final int? toFetch;

  /// Space the photos use in the cloud.
  final int? cloudBytes;
  final bool waitingForWifi;
  final PhotoProblem? problem;
  final bool running;

  PhotoStatus copyWith({
    bool? on,
    int? Function()? toSend,
    int? Function()? toFetch,
    int? Function()? cloudBytes,
    bool? waitingForWifi,
    PhotoProblem? Function()? problem,
    bool? running,
    PhotoOffer? Function()? offer,
    bool? downloading,
    int? toRewrite,
  }) => PhotoStatus(
    toRewrite: toRewrite ?? this.toRewrite,
    offer: offer == null ? this.offer : offer(),
    downloading: downloading ?? this.downloading,
    on: on ?? this.on,
    toSend: toSend == null ? this.toSend : toSend(),
    toFetch: toFetch == null ? this.toFetch : toFetch(),
    cloudBytes: cloudBytes == null ? this.cloudBytes : cloudBytes(),
    waitingForWifi: waitingForWifi ?? this.waitingForWifi,
    problem: problem == null ? this.problem : problem(),
    running: running ?? this.running,
  );
}

/// Photos in the cloud that this phone lacks, offered for download while
/// photo backup is off (FR-022).
@immutable
class PhotoOffer {
  const PhotoOffer({required this.count, required this.bytes});

  final int count;

  /// Their size in the cloud, which is what the download costs.
  final int bytes;

  @override
  bool operator ==(Object other) =>
      other is PhotoOffer && other.count == count && other.bytes == bytes;

  @override
  int get hashCode => Object.hash(count, bytes);
}

/// Sends, fetches and cleans up photos (specs/005-photo-sync). Runs after
/// each sync of the state files and never holds it up. One photo at a
/// time; before each one it checks that photo backup is still on, the
/// phone still connected and the network allowed.
class PhotoSync {
  PhotoSync({
    required AppDatabase db,
    required this._photos,
    required this._items,
    required this._account,
    required this._shared,
    required this._compressor,
    required this._device,
    DateTime Function()? now,
    this._encryption,
  }) : _db = db,
       _now = now ?? DateTime.now,
       _settings = LocalSettingsStore(db);

  final AppDatabase _db;
  final PhotoStore _photos;
  final ItemRepository _items;
  final Account _account;
  final SharedSettingsStore _shared;
  final PhotoCompressor _compressor;
  final Device _device;

  /// The account's encryption; null in tests of increment 4.
  final Encryption? _encryption;
  final DateTime Function() _now;
  final LocalSettingsStore _settings;

  /// Fetching stops when it would leave less than this free (FR-018).
  static const spaceMargin = 200 * 1024 * 1024;

  /// Typical size of a photo in the cloud, when none can be measured.
  static const typicalPhotoBytes = 350 * 1024;

  final _status = ValueNotifier(const PhotoStatus());
  ValueListenable<PhotoStatus> get status => _status;

  Future<void>? _running;
  bool _again = false;
  bool _stopped = false;
  bool _disposed = false;

  /// Photos that could not be compressed in this session; tried again at
  /// the next start.
  final _unreadable = <String>{};

  void _update(PhotoStatus Function(PhotoStatus) change) {
    if (!_disposed) _status.value = change(_status.value);
  }

  /// One pass over the photos; a call during a pass runs once more after
  /// it. Never throws.
  Future<void> run() {
    _stopped = false;
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  /// Shows the state saved by the last session.
  Future<void> start() async {
    final problem = await _settings.photoProblem();
    final bytes = await _settings.photoCloudBytes();
    final on = await _shared.photoBackup();
    final downloading =
        !on && await _settings.photoOffer() == PhotoOfferAnswer.accepted;
    _update(
      (s) => s.copyWith(
        on: on,
        downloading: downloading,
        problem: () => problem,
        cloudBytes: () => bytes,
        waitingForWifi: problem == PhotoProblem.waitingForWifi,
      ),
    );
  }

  /// Completes when no pass is running.
  Future<void> get idle => _running ?? Future.value();

  /// Ends the current pass after the photo in progress.
  void stop() => _stopped = true;

  void dispose() {
    _disposed = true;
    _stopped = true;
    _status.dispose();
  }

  Future<void> _loop() async {
    do {
      _again = false;
      _update((s) => s.copyWith(running: true));
      try {
        await _pass();
      } on Object catch (error) {
        debugPrint('Photo sync failed: $error');
        await _problem(PhotoProblem.unknown);
      }
      _update((s) => s.copyWith(running: false));
    } while (_again && !_stopped);
  }

  /// Stores the owner's yes to the download offer, then fetches (FR-022).
  Future<void> acceptOffer() async {
    await _settings.setPhotoOffer(PhotoOfferAnswer.accepted);
    _update((s) => s.copyWith(offer: () => null));
    await run();
  }

  /// Stores the owner's no: the offer is not shown again on this phone.
  Future<void> declineOffer() async {
    await _settings.setPhotoOffer(PhotoOfferAnswer.declined);
    _update((s) => s.copyWith(offer: () => null));
  }

  /// True while photos may still be moved. Fetching is also allowed while
  /// the owner's accepted download runs with photo backup off; sending and
  /// deleting never are.
  Future<bool> _allowed({bool fetching = false}) async =>
      !_stopped &&
      !_disposed &&
      await _settings.account() != null &&
      (await _shared.photoBackup() ||
          (fetching &&
              await _settings.photoOffer() == PhotoOfferAnswer.accepted));

  Future<List<Item>> _liveItems() => (_db.select(
    _db.items,
  )..where((t) => t.deletedAt.isNull() & t.purged.not())).get();

  static bool _lacksPhoto(Item item) =>
      item.photoFile == null && item.photoId != null;

  Future<void> _pass() async {
    final on = await _shared.photoBackup();
    final connected = await _settings.account() != null;
    final answer = await _settings.photoOffer();
    final downloading = !on && answer == PhotoOfferAnswer.accepted;
    _update((s) => s.copyWith(on: on, downloading: downloading));

    // With encryption, the mode must be known before any photo moves. A
    // phone that holds no key and moves no photo needs no listing.
    final encryption = _encryption;
    final moving = on || downloading;
    if (connected &&
        encryption != null &&
        (moving || await encryption.holdsAnyKey())) {
      if (encryption.status.value.pending) return; // The sync sends it first.
      if (encryption.mode == null) {
        final store = await _account.store();
        if (store == null) return _problem(PhotoProblem.signInNeeded);
        try {
          await encryption.resolve(store, await store.list());
        } on CloudFailure catch (failure) {
          return _problem(_problemOf(failure));
        }
      }
      // Without the key, no photo moves (FR-006).
      if (encryption.mode is LockedMode) return;
    }

    if (!connected || !moving) {
      // Nothing moves, so nothing to report.
      if (_status.value.problem != null) await _problem(null);
      if (connected && !on && answer == null) {
        await _checkOffer();
      } else {
        _update((s) => s.copyWith(offer: () => null));
      }
      // Photos already in the cloud are still rewritten to the account's
      // form, so that nothing readable stays (spec, edge cases).
      if (connected &&
          encryption != null &&
          encryption.mode != null &&
          encryption.involved) {
        final store = await _account.store();
        if (store == null) return;
        try {
          final listed = {
            for (final photo in await store.listPhotos()) photo.photoId: photo,
          };
          await _problem(await _rewrite(store, listed));
        } on CloudFailure catch (failure) {
          await _problem(_problemOf(failure));
        }
      }
      return;
    }
    _update((s) => s.copyWith(offer: () => null));
    final store = await _account.store();
    if (store == null) return _problem(PhotoProblem.signInNeeded);

    final List<CloudPhoto> cloud;
    try {
      cloud = await store.listPhotos();
    } on CloudFailure catch (failure) {
      return _problem(_problemOf(failure));
    }
    final listed = {for (final photo in cloud) photo.photoId: photo};
    final bytes = cloud.fold(0, (sum, photo) => sum + photo.size);
    await _settings.setPhotoCloudBytes(bytes);

    final live = await _liveItems();
    final toSend =
        live
            .where(
              (i) =>
                  !downloading &&
                  i.photoFile != null &&
                  i.photoId != null &&
                  !i.photoIsCopy &&
                  !listed.containsKey(i.photoId) &&
                  !_unreadable.contains(i.photoId),
            )
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final toFetch =
        live
            .where(
              (i) =>
                  _lacksPhoto(i) &&
                  listed.containsKey(i.photoId) &&
                  // A photo sealed with a key this phone lacks is not
                  // fetched, and not counted as damaged.
                  _canOpen(listed[i.photoId]!),
            )
            .toList()
          // The photos just taken on the other phone come first.
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _update(
      (s) => s.copyWith(
        toSend: () => toSend.length,
        toFetch: () => toFetch.length,
        cloudBytes: () => bytes,
        waitingForWifi: false,
      ),
    );

    var problem = downloading ? null : await _send(store, toSend, listed);
    // A full Drive stops sending, not fetching.
    if (problem == null || problem == PhotoProblem.driveFull) {
      final fetchProblem = await _fetch(store, toFetch, listed);
      problem ??= fetchProblem;
    }
    // The rewrite comes after sends and fetches (data-model.md, Rewrite).
    if (problem == null ||
        problem == PhotoProblem.damagedPhoto ||
        problem == PhotoProblem.waitingForWifi) {
      problem = await _rewrite(store, listed) ?? problem;
    }
    if (downloading) {
      // The download ends once a pass leaves nothing to fetch.
      if (problem == null && !_stopped && _status.value.toFetch == 0) {
        await _settings.setPhotoOffer(PhotoOfferAnswer.done);
        _update((s) => s.copyWith(downloading: false));
      }
    } else if (problem != PhotoProblem.offline &&
        problem != PhotoProblem.signInNeeded) {
      await _cleanUp(store, listed);
    }
    await _problem(problem);
  }

  /// With photo backup off and no answer yet: offers the cloud photos of
  /// the items this phone lacks. Lists the cloud only when some photo is
  /// missing, so that a complete phone makes no photo call (SC-001).
  Future<void> _checkOffer() async {
    final missing = (await _liveItems()).where(_lacksPhoto).toList();
    PhotoOffer? offer;
    if (missing.isNotEmpty) {
      final store = await _account.store();
      if (store == null) return;
      final List<CloudPhoto> cloud;
      try {
        cloud = await store.listPhotos();
      } on CloudFailure {
        return; // Asked at a later pass.
      }
      final listed = {for (final photo in cloud) photo.photoId: photo};
      final found = [for (final item in missing) ?listed[item.photoId]];
      if (found.isNotEmpty) {
        offer = PhotoOffer(
          count: found.length,
          bytes: found.fold(0, (sum, photo) => sum + photo.size),
        );
      }
    }
    // The answer may have come while the cloud was listed.
    if (await _settings.photoOffer() != null) offer = null;
    _update((s) => s.copyWith(offer: () => offer));
  }

  /// Sends [toSend], oldest first. Returns the problem that stopped it.
  Future<PhotoProblem?> _send(
    CloudStore store,
    List<Item> toSend,
    Map<String, CloudPhoto> listed,
  ) async {
    var left = toSend.length;
    for (final item in toSend) {
      if (!await _allowed()) return null;
      if (await _settings.photoWifiOnly() && !await _device.isUnmetered()) {
        _update((s) => s.copyWith(waitingForWifi: true));
        return PhotoProblem.waitingForWifi;
      }
      final photoId = item.photoId!;
      final CompressedPhoto photo;
      try {
        photo = await _compressor.compress(_photos.photo(item.photoFile!));
      } on Object catch (error) {
        // The original stays as it is; it is tried again next session.
        debugPrint('Photo $photoId could not be compressed: $error');
        _unreadable.add(photoId);
        _update((s) => s.copyWith(toSend: () => --left));
        continue;
      }
      final CloudPhotoBlob blob;
      try {
        blob =
            _encryption?.photoBlob(photo, photoId) ??
            CloudPhotoBlob.plain(photo);
        await store.writePhoto(photoId, blob);
      } on CloudFailure catch (failure) {
        return _problemOf(failure);
      }
      listed[photoId] = CloudPhoto(
        photoId: photoId,
        size: blob.bytes.length,
        md5: md5.convert(blob.bytes).toString(),
        sha256: blob.sha256,
        createdAt: _now().toUtc(),
        keyId: blob.keyId,
      );
      _update(
        (s) => s.copyWith(
          toSend: () => --left,
          cloudBytes: () => (s.cloudBytes ?? 0) + photo.bytes.length,
        ),
      );
    }
    return null;
  }

  /// How long a photo stays after it was sent, and after its item was
  /// deleted (research.md, "Deleting photos from the cloud").
  static const keepFor = Duration(hours: 24);

  /// Deletes the cloud photos that no item needs any more (FR-015).
  Future<void> _cleanUp(
    CloudStore store,
    Map<String, CloudPhoto> listed,
  ) async {
    final now = _now().toUtc();
    final recent = now.subtract(keepFor).millisecondsSinceEpoch;
    final rows = await _db.select(_db.items).get();
    final needed = {
      for (final row in rows)
        if (row.photoId != null &&
            (row.deletedAt == null || row.deletedChangedAt > recent))
          row.photoId!,
    };
    for (final photo in [...listed.values]) {
      if (needed.contains(photo.photoId)) continue;
      if (now.difference(photo.createdAt) < keepFor) continue;
      if (!await _allowed()) return;
      try {
        await store.deletePhoto(photo.photoId);
      } on CloudFailure {
        return; // Tried again at the next pass.
      }
      listed.remove(photo.photoId);
      _update(
        (s) => s.copyWith(cloudBytes: () => (s.cloudBytes ?? 0) - photo.size),
      );
    }
    await _settings.setPhotoCloudBytes(
      listed.values.fold(0, (sum, photo) => sum + photo.size),
    );
  }

  /// Fetches [toFetch] in order. Returns the problem that stopped it, or
  /// [PhotoProblem.damagedPhoto] when a damaged copy was removed.
  Future<PhotoProblem?> _fetch(
    CloudStore store,
    List<Item> toFetch,
    Map<String, CloudPhoto> listed,
  ) async {
    var left = toFetch.length;
    var damaged = false;
    for (final item in toFetch) {
      if (!await _allowed(fetching: true)) return null;
      if (await _settings.photoWifiOnly() && !await _device.isUnmetered()) {
        _update((s) => s.copyWith(waitingForWifi: true));
        return PhotoProblem.waitingForWifi;
      }
      final cloud = listed[item.photoId]!;
      if (await _device.freeBytes() - cloud.size < spaceMargin) {
        return PhotoProblem.phoneFull;
      }
      final Uint8List bytes;
      try {
        bytes = await store.readPhoto(cloud.photoId);
      } on CloudFailure catch (failure) {
        return _problemOf(failure);
      }
      if (md5.convert(bytes).toString() != cloud.md5) {
        // Damaged on the way: fetched again at the next pass.
        continue;
      }
      final Uint8List jpeg;
      try {
        jpeg = _usableJpeg(bytes, cloud);
      } on MissingKey {
        // Sealed with a key this phone lacks: not damage.
        _update((s) => s.copyWith(toFetch: () => --left));
        continue;
      } on DamagedPhoto {
        // Damaged in the cloud: removed, so that the phone holding the
        // original sends it again (User Story 6, scenario 3).
        damaged = true;
        listed.remove(cloud.photoId);
        try {
          await store.deletePhoto(cloud.photoId);
        } on CloudFailure {
          // Tried again at the next pass.
        }
        _update((s) => s.copyWith(toFetch: () => --left));
        continue;
      }
      final String photoFile;
      try {
        photoFile = await _photos.saveCopy(cloud.photoId, jpeg);
      } on RecordFailure {
        return PhotoProblem.phoneFull;
      }
      if (!await _items.attachFetchedPhoto(item.id, photoFile)) {
        // The item changed meanwhile; keep only what a row refers to.
        final row = await (_db.select(
          _db.items,
        )..where((t) => t.id.equals(item.id))).getSingleOrNull();
        if (row?.photoFile != photoFile) await _photos.remove(photoFile);
      }
      _update((s) => s.copyWith(toFetch: () => --left));
    }
    return damaged ? PhotoProblem.damagedPhoto : null;
  }

  bool _canOpen(CloudPhoto photo) =>
      _encryption?.canOpen(photo.keyId) ?? photo.keyId == null;

  /// The JPEG of a downloaded copy, checked: a plain copy by its hash, a
  /// sealed one by its tag (FR-004). Throws [DamagedPhoto], or
  /// [MissingKey] when this phone lacks the sealing key.
  Uint8List _usableJpeg(Uint8List bytes, CloudPhoto cloud) {
    if (Seal.isSealed(bytes)) {
      final ring = _encryption?.ring ?? KeyRing.empty;
      final jpeg = CloudPhotoBlob.open(bytes, ring, cloud.photoId);
      if (!PhotoCheck.isWholeJpeg(jpeg)) {
        throw const DamagedPhoto('not a whole JPEG');
      }
      return jpeg;
    }
    final hash = cloud.sha256;
    if (hash == null || !PhotoCheck.isUsable(bytes, hash)) {
      throw const DamagedPhoto('hash does not match');
    }
    return bytes;
  }

  /// Rewrites, in place, the photos not in the account's form, one at a
  /// time and under the Wi-Fi only choice (data-model.md, Rewrite.photos).
  /// Returns the problem that stopped it.
  Future<PhotoProblem?> _rewrite(
    CloudStore store,
    Map<String, CloudPhoto> listed,
  ) async {
    final encryption = _encryption;
    if (encryption == null || encryption.mode is LockedMode) return null;
    final todo = [
      for (final photo in listed.values)
        if (encryption.outOfForm(photo.keyId) &&
            encryption.canOpen(photo.keyId))
          photo,
    ];
    var left = todo.length;
    Future<void> report({bool waiting = false}) async {
      _update((s) => s.copyWith(toRewrite: left));
      await encryption.reportPhotosLeft(left, waitingForWifi: waiting);
    }

    await report();
    var damaged = false;
    for (final cloud in todo) {
      if (_stopped || _disposed || await _settings.account() == null) break;
      if (await _settings.photoWifiOnly() && !await _device.isUnmetered()) {
        _update((s) => s.copyWith(waitingForWifi: true));
        await report(waiting: true);
        return PhotoProblem.waitingForWifi;
      }
      final Uint8List bytes;
      try {
        bytes = await store.readPhoto(cloud.photoId);
      } on CloudFailure catch (failure) {
        return _problemOf(failure);
      }
      if (md5.convert(bytes).toString() != cloud.md5) continue;
      final CompressedPhoto photo;
      try {
        photo = CompressedPhoto.fromJpeg(_usableJpeg(bytes, cloud));
      } on MissingKey {
        continue;
      } on Object {
        // Damaged in the cloud: removed, as when fetching, so that the
        // phone holding the original sends it again.
        damaged = true;
        listed.remove(cloud.photoId);
        try {
          await store.deletePhoto(cloud.photoId);
        } on CloudFailure {
          // Tried again at the next pass.
        }
        left--;
        await report();
        continue;
      }
      final blob = encryption.photoBlob(photo, cloud.photoId);
      try {
        await store.writePhoto(cloud.photoId, blob);
      } on CloudFailure catch (failure) {
        return _problemOf(failure);
      }
      listed[cloud.photoId] = CloudPhoto(
        photoId: cloud.photoId,
        size: blob.bytes.length,
        md5: md5.convert(blob.bytes).toString(),
        sha256: blob.sha256,
        createdAt: cloud.createdAt,
        keyId: blob.keyId,
      );
      left--;
      await report();
    }
    return damaged ? PhotoProblem.damagedPhoto : null;
  }

  /// Estimated cloud space for the photos not yet sent: compresses up to
  /// 3 of them, and nothing is sent.
  Future<int> estimateBytes() async {
    Set<String> listed = const {};
    try {
      final store = await _account.store();
      if (store != null) {
        listed = {for (final p in await store.listPhotos()) p.photoId};
      }
    } on CloudFailure {
      // Count every photo, then.
    }
    final originals =
        await (_db.select(_db.items)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.purged.not() &
                  t.photoFile.isNotNull() &
                  t.photoIsCopy.not(),
            ))
            .get();
    final toSend = [
      for (final i in originals)
        if (!listed.contains(i.photoId)) i,
    ];
    if (toSend.isEmpty) return 0;
    final sizes = <int>[];
    for (final item in toSend.take(3)) {
      try {
        final photo = await _compressor.compress(
          _photos.photo(item.photoFile!),
        );
        sizes.add(photo.bytes.length);
      } on Object {
        // Use the typical size for this one.
      }
    }
    final average = sizes.isEmpty
        ? typicalPhotoBytes
        : sizes.reduce((a, b) => a + b) ~/ sizes.length;
    return average * toSend.length;
  }

  Future<void> _problem(PhotoProblem? problem) async {
    await _settings.setPhotoProblem(problem);
    _update((s) => s.copyWith(problem: () => problem));
  }

  static PhotoProblem _problemOf(CloudFailure failure) =>
      switch (failure.kind) {
        CloudFailureKind.offline => PhotoProblem.offline,
        CloudFailureKind.signInNeeded => PhotoProblem.signInNeeded,
        CloudFailureKind.driveFull => PhotoProblem.driveFull,
        CloudFailureKind.unknown => PhotoProblem.unknown,
      };
}
