import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../data/local_settings.dart';
import '../data/stamp_clock.dart';
import '../crypto/data_key.dart';
import '../crypto/seal.dart';
import 'apart.dart';
import 'account.dart';
import 'cloud_store.dart';
import 'codec.dart';
import 'encryption.dart';
import 'merge.dart';
import 'photo_sync.dart';
import 'snapshot.dart';
import 'sync_state.dart';

enum SyncResult { done, notConnected, failed }

/// What Settings and the home screen show about sync.
@immutable
class SyncStatus {
  const SyncStatus({
    this.supported = true,
    this.account,
    this.lastSyncAt,
    this.syncing = false,
    this.problem,
    this.offerDismissed = true,
  });

  final bool supported;

  /// The connected account; null when not connected.
  final String? account;
  final DateTime? lastSyncAt;
  final bool syncing;
  final SyncProblem? problem;

  /// True once the one-time backup offer was answered (or until the saved
  /// state is read).
  final bool offerDismissed;

  bool get connected => account != null;

  SyncStatus copyWith({
    String? Function()? account,
    DateTime? Function()? lastSyncAt,
    bool? syncing,
    SyncProblem? Function()? problem,
    bool? offerDismissed,
  }) => SyncStatus(
    supported: supported,
    account: account == null ? this.account : account(),
    lastSyncAt: lastSyncAt == null ? this.lastSyncAt : lastSyncAt(),
    syncing: syncing ?? this.syncing,
    problem: problem == null ? this.problem : problem(),
    offerDismissed: offerDismissed ?? this.offerDismissed,
  );

  @override
  bool operator ==(Object other) =>
      other is SyncStatus &&
      other.supported == supported &&
      other.account == account &&
      other.lastSyncAt == lastSyncAt &&
      other.syncing == syncing &&
      other.problem == problem &&
      other.offerDismissed == offerDismissed;

  @override
  int get hashCode => Object.hash(
    supported,
    account,
    lastSyncAt,
    syncing,
    problem,
    offerDismissed,
  );
}

/// Runs one sync at a time: read the other phones' changed files, merge,
/// save locally, upload this phone's file if it changed.
/// See specs/004-cloud-sync/contracts/app-interfaces.md.
class SyncEngine {
  SyncEngine({
    required AppDatabase db,
    required StampClock stamps,
    required Account account,
    this._now = DateTime.now,
    this._photos,
    this._encryption,
  }) : _account = account,
       _stamps = stamps,
       _settings = LocalSettingsStore(db),
       _state = SyncState(db, stamps),
       _status = ValueNotifier(SyncStatus(supported: account.supported));

  final Account _account;
  final StampClock _stamps;
  final DateTime Function() _now;
  final LocalSettingsStore _settings;
  final SyncState _state;
  final ValueNotifier<SyncStatus> _status;

  /// Photo transfers, started after each sync and never awaited by it.
  final PhotoSync? _photos;

  /// The account's encryption (specs/006-cloud-encryption); null in
  /// tests of increments 3 and 4, where every file is plain.
  final Encryption? _encryption;

  Future<SyncResult>? _running;
  bool _again = false;

  static const _prefix = 'state-';
  static const _suffix = '.json.gz';

  ValueListenable<SyncStatus> get status => _status;
  SyncStatus get current => _status.value;

  void dispose() => _status.dispose();

  void _update(SyncStatus Function(SyncStatus) change) {
    _status.value = change(_status.value);
  }

  /// Completes when [start] has read the saved state.
  Future<void> get started => _started ?? start();
  Future<void>? _started;

  /// Stamp of the latest deletion still in force; see [SyncScheduler].
  Future<int?> lastDeletionAt() => _state.lastDeletionAt();

  /// Reads the saved state at start-up and signs in again silently when
  /// the phone was connected. Never throws.
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    try {
      final account = await _settings.account();
      final last = await _settings.lastSyncAt();
      final problem = await _settings.problem();
      final dismissed = await _settings.offerDismissed();
      _update(
        (s) => s.copyWith(
          account: () => account,
          lastSyncAt: () => _time(last),
          problem: () => problem,
          offerDismissed: dismissed,
        ),
      );
      if (account != null && _account.supported) await _account.restore();
    } on Object catch (error) {
      debugPrint('Sync start failed: $error');
    }
  }

  /// Hides the backup offer for good; connecting stays in Settings.
  Future<void> dismissOffer() async {
    await _settings.setOfferDismissed();
    _update((s) => s.copyWith(offerDismissed: true));
  }

  /// Asks the owner to connect, then runs the first sync. The account
  /// email, or null when cancelled or refused.
  Future<String?> connect() async {
    final email = await _account.connect();
    if (email == null) return null;
    await _settings.setAccount(email);
    await _settings.setOfferDismissed();
    _update((s) => s.copyWith(account: () => email, offerDismissed: true));
    await syncOnce();
    return email;
  }

  /// Stops syncing on this phone. Local data and the cloud copy stay.
  Future<void> disconnect() async {
    _photos?.stop();
    await _running;
    // The key is forgotten on this phone: connecting again asks for it.
    await _encryption?.forget();
    await _account.signOut();
    await _settings.setAccount(null);
    await _settings.setProblem(null);
    _update((s) => s.copyWith(account: () => null, problem: () => null));
  }

  /// One sync; a call during a sync runs once more after it. Never throws.
  Future<SyncResult> syncOnce() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  /// Runs [work], such as an import, while no sync runs: waits for a
  /// running sync, holds new ones until [work] ends, then requests one
  /// sync, also when [work] throws (specs/007-export-import-release,
  /// data-model.md, ImportRules.sync).
  Future<T> exclusive<T>(Future<T> Function() work) async {
    while (_running != null || _held != null) {
      await _running;
      await _held;
    }
    final held = Completer<void>();
    _held = held.future;
    try {
      return await work();
    } finally {
      _held = null;
      held.complete();
      unawaited(syncOnce());
    }
  }

  /// Set while [exclusive] work runs.
  Future<void>? _held;

  Future<SyncResult> _loop() async {
    while (_held != null) {
      await _held;
    }
    SyncResult result;
    do {
      _again = false;
      result = await _syncGuarded();
    } while (_again && result == SyncResult.done);
    return result;
  }

  Future<SyncResult> _syncGuarded() async {
    if (await _settings.account() == null) return SyncResult.notConnected;
    _update((s) => s.copyWith(syncing: true));
    try {
      final problem = await _sync();
      await _settings.setLastSyncAt(_now().toUtc().millisecondsSinceEpoch);
      await _finish(problem);
      // Photos move after the state files, without holding them up. A
      // phone without the key moves none.
      if (problem != SyncProblem.passphraseNeeded) unawaited(_photos?.run());
      return SyncResult.done;
    } on CloudFailure catch (failure) {
      await _finish(switch (failure.kind) {
        CloudFailureKind.offline => SyncProblem.offline,
        CloudFailureKind.signInNeeded => SyncProblem.signInNeeded,
        CloudFailureKind.driveFull => SyncProblem.driveFull,
        CloudFailureKind.unknown => SyncProblem.unknown,
      });
      return SyncResult.failed;
    } on Object catch (error) {
      debugPrint('Sync failed: $error');
      await _finish(SyncProblem.unknown);
      return SyncResult.failed;
    }
  }

  Future<void> _finish(SyncProblem? problem) async {
    await _settings.setProblem(problem);
    final last = await _settings.lastSyncAt();
    _update(
      (s) => s.copyWith(
        syncing: false,
        problem: () => problem,
        lastSyncAt: () => _time(last),
      ),
    );
  }

  /// Returns a problem that did not stop the sync, such as a damaged file
  /// from another phone; throws [CloudFailure] when the cloud fails.
  // Decoding, merging and encoding take a while with thousands of items:
  // they run on another isolate, so that the screen keeps drawing. Plain
  // functions, so that each closure sent holds nothing but its arguments.
  static Future<Snapshot> _decodeApart(
    Uint8List bytes,
    KeyRing ring,
    String name,
  ) => runApart(
    () => Snapshot.fromJson(Codec.decode(CloudBlob.open(bytes, ring, name))),
  );

  static Future<Snapshot> _mergeApart(List<Snapshot> all, String device) =>
      runApart(
        () => merge(all, device: device, writtenAt: all.first.writtenAt),
      );

  static Future<String> _hashApart(Snapshot snapshot) =>
      runApart(() => Codec.hashOf(snapshot.toJson()..remove('writtenAt')));

  /// Compresses, then seals when [key] is given: compression always comes
  /// first (constitution V).
  static Future<CloudBlob> _encodeApart(
    Snapshot snapshot,
    DataKey? key,
    String name,
  ) => runApart(() {
    final blob = Codec.encode(snapshot.toJson());
    return key == null
        ? CloudBlob.plain(blob)
        : CloudBlob.sealed(blob, key, name);
  });

  bool _isStateFile(String name) =>
      name.startsWith(_prefix) && name.endsWith(_suffix);

  Future<SyncProblem?> _sync() async {
    final store = await _account.store();
    if (store == null) {
      throw const CloudFailure(CloudFailureKind.signInNeeded);
    }
    final deviceId = await _settings.deviceId();
    final own = '$_prefix$deviceId$_suffix';
    final encryption = _encryption;
    SyncProblem? problem;

    // A key switched on offline goes first, so that no file is written in
    // another form before its envelope is in the cloud.
    await encryption?.flushPending(store);
    final files = await store.list();
    final mode = await encryption?.resolve(store, files) ?? const PlainMode();
    if (mode is LockedMode) {
      // Without the key nothing is read, written or deleted; local data
      // stays as it is (FR-006).
      return SyncProblem.passphraseNeeded;
    }
    final ring = encryption?.ring ?? KeyRing.empty;
    bool outOfForm(CloudFile file) =>
        encryption?.outOfForm(file.keyId) ?? false;

    final remote = <Snapshot>[];
    final read = <CloudFile>[];
    final stale = <CloudFile>[];
    for (final file in files) {
      if (file.name == own || !_isStateFile(file.name)) continue;
      if (await _settings.seen(file.name) == file.checksum) {
        if (outOfForm(file)) stale.add(file);
        continue;
      }
      final bytes = await store.read(file.name);
      try {
        remote.add(await _decodeApart(bytes, ring, file.name));
        read.add(file);
        if (outOfForm(file)) stale.add(file);
      } on MissingKey {
        // Sealed with a key this phone never held: not damage. Its phone
        // writes it again in the current form.
        if (outOfForm(file)) stale.add(file);
      } on NewerFormat {
        problem = SyncProblem.newerVersion;
      } on DamagedFile {
        problem ??= SyncProblem.damagedFile;
      }
    }

    if (remote.isNotEmpty) {
      final local = await _state.export(deviceId);
      final merged = await _mergeApart([local, ...remote], deviceId);
      await _state.apply(merged);
    }
    for (final file in read) {
      await _settings.setSeen(file.name, file.checksum);
    }
    // Merged and saved first: the other phones still hold this data and
    // write it again in the current form (data-model.md, Rewrite).
    for (final file in stale) {
      await store.delete(file.name);
    }

    final snapshot = await _state.export(deviceId);
    final hash = await _hashApart(snapshot);
    final formHash = '${encryption?.form ?? 'plain'}:$hash';
    final ownFile = files.where((f) => f.name == own).firstOrNull;
    if (formHash != await _settings.uploadedHash() ||
        ownFile == null ||
        outOfForm(ownFile)) {
      final key = mode is SealedMode ? mode.key : null;
      final blob = await _encodeApart(snapshot, key, own);
      await store.write(own, blob);
      if (kDebugMode) {
        debugPrint(
          'Sync: uploaded ${blob.bytes.length} bytes '
          '(${blob.compressed.rawSize} before compression)',
        );
      }
      await _settings.setUploadedHash(formHash);
      encryption?.markRestored();
    }

    if (encryption != null) await _tidy(store, encryption, files, own, stale);
    return problem;
  }

  /// Envelopes, markers and keys the mode no longer needs; progress.
  Future<void> _tidy(
    CloudStore store,
    Encryption encryption,
    List<CloudFile> files,
    String own,
    List<CloudFile> stale,
  ) async {
    final gone = {for (final f in stale) f.name};
    final key = switch (encryption.mode) {
      SealedMode(:final key) => key.id,
      _ => null,
    };
    final stateFiles = [
      for (final f in files)
        if (_isStateFile(f.name) && !gone.contains(f.name))
          f.name == own
              ? CloudFile(
                  name: f.name,
                  checksum: f.checksum,
                  size: f.size,
                  keyId: key,
                )
              : f,
    ];
    await encryption.reportStateLeft(
      stateFiles.where((f) => encryption.outOfForm(f.keyId)).length,
    );
    List<CloudPhoto>? photos;
    if (encryption.involved) {
      photos = await store.listPhotos();
      await encryption.reportPhotosLeft(
        photos
            .where(
              (p) =>
                  encryption.outOfForm(p.keyId) && encryption.canOpen(p.keyId),
            )
            .length,
      );
    }
    await encryption.tidy(store, stateFiles, photos);
  }

  DateTime? _time(int? millis) => millis == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

  /// For tests: the stamp clock in use.
  @visibleForTesting
  StampClock get stamps => _stamps;
}
