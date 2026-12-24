import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../data/local_settings.dart';
import '../data/stamp_clock.dart';
import 'account.dart';
import 'cloud_store.dart';
import 'codec.dart';
import 'merge.dart';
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
    await _running;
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

  Future<SyncResult> _loop() async {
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
  Future<SyncProblem?> _sync() async {
    final store = await _account.store();
    if (store == null) {
      throw const CloudFailure(CloudFailureKind.signInNeeded);
    }
    final deviceId = await _settings.deviceId();
    final own = '$_prefix$deviceId$_suffix';
    SyncProblem? problem;

    final remote = <Snapshot>[];
    final read = <CloudFile>[];
    for (final file in await store.list()) {
      if (file.name == own ||
          !file.name.startsWith(_prefix) ||
          !file.name.endsWith(_suffix)) {
        continue;
      }
      if (await _settings.seen(file.name) == file.checksum) continue;
      final bytes = await store.read(file.name);
      try {
        remote.add(Snapshot.fromJson(Codec.decode(bytes)));
        read.add(file);
      } on NewerFormat {
        problem = SyncProblem.newerVersion;
      } on DamagedFile {
        problem ??= SyncProblem.damagedFile;
      }
    }

    if (remote.isNotEmpty) {
      final local = await _state.export(deviceId);
      await _state.apply(
        merge([local, ...remote], device: deviceId, writtenAt: local.writtenAt),
      );
    }
    for (final file in read) {
      await _settings.setSeen(file.name, file.checksum);
    }

    final json = (await _state.export(deviceId)).toJson();
    final hash = Codec.hashOf({...json}..remove('writtenAt'));
    if (hash != await _settings.uploadedHash()) {
      await store.write(own, Codec.encode(json));
      await _settings.setUploadedHash(hash);
    }
    return problem;
  }

  DateTime? _time(int? millis) => millis == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

  /// For tests: the stamp clock in use.
  @visibleForTesting
  StampClock get stamps => _stamps;
}
