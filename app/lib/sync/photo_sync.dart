import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../data/item_repository.dart';
import '../data/local_settings.dart';
import '../data/photo_store.dart';
import '../data/shared_settings.dart';
import 'account.dart';
import 'cloud_store.dart';
import 'device.dart';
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
  });

  /// Photo backup is switched on for the account.
  final bool on;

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
  }) => PhotoStatus(
    on: on ?? this.on,
    toSend: toSend == null ? this.toSend : toSend(),
    toFetch: toFetch == null ? this.toFetch : toFetch(),
    cloudBytes: cloudBytes == null ? this.cloudBytes : cloudBytes(),
    waitingForWifi: waitingForWifi ?? this.waitingForWifi,
    problem: problem == null ? this.problem : problem(),
    running: running ?? this.running,
  );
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

  /// True while photos may still be moved.
  Future<bool> _allowed() async =>
      !_stopped &&
      !_disposed &&
      await _settings.account() != null &&
      await _shared.photoBackup();

  Future<void> _pass() async {
    final on = await _shared.photoBackup();
    final connected = await _settings.account() != null;
    _update((s) => s.copyWith(on: on));
    if (!on || !connected) return;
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

    final live = await (_db.select(
      _db.items,
    )..where((t) => t.deletedAt.isNull() & t.purged.not())).get();
    final toSend =
        live
            .where(
              (i) =>
                  i.photoFile != null &&
                  i.photoId != null &&
                  !i.photoIsCopy &&
                  !listed.containsKey(i.photoId) &&
                  !_unreadable.contains(i.photoId),
            )
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    _update(
      (s) => s.copyWith(
        toSend: () => toSend.length,
        cloudBytes: () => bytes,
        waitingForWifi: false,
      ),
    );

    final problem = await _send(store, toSend, listed);
    await _problem(problem);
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
      try {
        await store.writePhoto(photoId, photo);
      } on CloudFailure catch (failure) {
        return _problemOf(failure);
      }
      listed[photoId] = CloudPhoto(
        photoId: photoId,
        size: photo.bytes.length,
        md5: md5.convert(photo.bytes).toString(),
        sha256: photo.sha256,
        createdAt: _now().toUtc(),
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
