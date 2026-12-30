import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../crypto/data_key.dart';
import '../crypto/kdf.dart';
import '../crypto/key_envelope.dart';
import '../crypto/key_vault.dart';
import '../crypto/seal.dart';
import '../data/database.dart';
import '../data/local_settings.dart';
import '../data/stamp_clock.dart';
import 'account.dart';
import 'cloud_store.dart';
import 'codec.dart';
import 'photo_codec.dart';

/// The account's encryption mode, worked out at each sync from the key
/// envelopes and off markers in the cloud (data-model.md, AccountMode).
sealed class AccountMode {
  const AccountMode();
}

/// Files are plain compressed files, as in increment 4.
final class PlainMode extends AccountMode {
  const PlainMode();
}

/// Files are sealed with [key], which this phone holds.
final class SealedMode extends AccountMode {
  const SealedMode(this.key);

  final DataKey key;
}

/// Files are sealed with the key of [envelope], which this phone lacks:
/// nothing is sent until the owner enters the passphrase or code.
final class LockedMode extends AccountMode {
  const LockedMode(this.envelope);

  final KeyEnvelope envelope;
}

enum ModeKind { plain, sealed, locked }

/// What Settings and the home screen show about encryption.
@immutable
class EncryptionStatus {
  const EncryptionStatus({
    this.mode,
    this.rewriteLeft = 0,
    this.photosWaitingForWifi = false,
    this.pending = false,
    this.restored = true,
  });

  /// Null until the first sync of this session resolved it.
  final ModeKind? mode;

  /// Cloud files still in the old form.
  final int rewriteLeft;

  /// Some photos wait for Wi-Fi to be rewritten.
  final bool photosWaitingForWifi;

  /// Switched on while offline: the envelope is sent at the next sync.
  final bool pending;

  /// False on a phone that has never uploaded its own state: a new phone
  /// or a reinstall, which has restored nothing yet.
  final bool restored;

  bool get on => mode == ModeKind.sealed || mode == ModeKind.locked || pending;
  bool get holdsKey => mode == ModeKind.sealed;

  EncryptionStatus copyWith({
    ModeKind? Function()? mode,
    int? rewriteLeft,
    bool? photosWaitingForWifi,
    bool? pending,
    bool? restored,
  }) => EncryptionStatus(
    mode: mode == null ? this.mode : mode(),
    rewriteLeft: rewriteLeft ?? this.rewriteLeft,
    photosWaitingForWifi: photosWaitingForWifi ?? this.photosWaitingForWifi,
    pending: pending ?? this.pending,
    restored: restored ?? this.restored,
  );

  @override
  bool operator ==(Object other) =>
      other is EncryptionStatus &&
      other.mode == mode &&
      other.rewriteLeft == rewriteLeft &&
      other.photosWaitingForWifi == photosWaitingForWifi &&
      other.pending == pending &&
      other.restored == restored;

  @override
  int get hashCode =>
      Object.hash(mode, rewriteLeft, photosWaitingForWifi, pending, restored);
}

/// A key made by [Encryption.prepare] or [Encryption.startOver]: nothing is
/// written until [Encryption.commit]. The [code] is shown once.
final class PendingKey {
  const PendingKey._(
    this.envelope,
    this.key,
    this.code, {
    this.startOver = false,
  });

  final KeyEnvelope envelope;
  final DataKey key;
  final RecoveryCode code;
  final bool startOver;
}

/// The owner's encryption choice for the account, and the keys of this
/// phone (specs/006-cloud-encryption/contracts/app-interfaces.md).
class Encryption {
  Encryption({
    required AppDatabase db,
    required this._vault,
    required this._kdf,
    required this._stamps,
    required this._account,
  }) : _settings = LocalSettingsStore(db);

  final KeyVault _vault;
  final Kdf _kdf;
  final StampClock _stamps;
  final Account _account;
  final LocalSettingsStore _settings;

  /// Runs a sync after a change; set by the app to the scheduler's
  /// `syncNow`.
  Future<void> Function()? onChanged;

  final _status = ValueNotifier(const EncryptionStatus());
  bool _disposed = false;

  ValueListenable<EncryptionStatus> get status => _status;

  AccountMode? _mode;
  KeyRing _ring = KeyRing.empty;

  /// Latest revision of each key's envelope, from the last listing.
  var _envelopes = <KeyId, KeyEnvelope>{};

  /// Envelope and marker files of the last listing.
  var _keyFiles = <CloudFile>[];

  int _stateLeft = 0;
  int _photosLeft = 0;

  /// True when this phone holds a key for the account, read from the
  /// vault without any cloud call.
  Future<bool> holdsAnyKey() async =>
      _ring.keys.isNotEmpty || (await _readRing()).keys.isNotEmpty;

  /// The mode of the last sync; null before the first one.
  AccountMode? get mode => _mode;

  /// The keys this phone holds, as of the last sync.
  KeyRing get ring => _ring;

  /// True once this account has an envelope in the cloud, or this phone
  /// holds a key: photos may then need a rewrite.
  bool get involved =>
      _mode is SealedMode || _envelopes.isNotEmpty || _ring.keys.isNotEmpty;

  void dispose() {
    _disposed = true;
    _status.dispose();
  }

  void _update(EncryptionStatus Function(EncryptionStatus) change) {
    if (!_disposed) _status.value = change(_status.value);
  }

  /// Shows the state saved by the last session.
  Future<void> start() async {
    final left = await _settings.rewriteLeft();
    final pending = await _settings.pendingEnvelope() != null;
    final restored = await _settings.uploadedHash() != null;
    _update(
      (s) =>
          s.copyWith(rewriteLeft: left, pending: pending, restored: restored),
    );
  }

  Future<String> _accountOrThrow() async {
    final account = await _settings.account();
    if (account == null) throw StateError('cloud backup is not connected');
    return account;
  }

  Future<KeyRing> _readRing() async {
    final account = await _settings.account();
    return account == null ? KeyRing.empty : _vault.read(account);
  }

  Future<void> _writeRing(KeyRing ring) async {
    _ring = ring;
    await _vault.write(await _accountOrThrow(), ring);
  }

  /// Writes the envelope of a key switched on while offline, before the
  /// listing (data-model.md, "Switching on while offline"). Throws
  /// [CloudFailure] when it cannot, so that the sync stops before anything
  /// is written in another form.
  Future<void> flushPending(CloudStore store) async {
    final text = await _settings.pendingEnvelope();
    if (text == null) return;
    final json = jsonDecode(text) as Map<String, Object?>;
    final envelope = KeyEnvelope.fromJson(
      json['envelope']! as Map<String, Object?>,
      revision: json['revision']! as int,
    );
    await _writeEnvelope(store, envelope);
    await _settings.setPendingEnvelope(null);
    _update((s) => s.copyWith(pending: false));
  }

  Future<void> _writeEnvelope(CloudStore store, KeyEnvelope envelope) =>
      store.write(
        envelope.fileName,
        CloudBlob.plain(Codec.encode(envelope.toJson())),
      );

  /// Reads the envelopes and markers of [files] and works out the mode.
  /// Throws [CloudFailure] when the cloud fails.
  Future<AccountMode> resolve(CloudStore store, List<CloudFile> files) async {
    var ring = await _readRing();

    final latest = <KeyId, (int, String)>{};
    _keyFiles = [];
    for (final file in files) {
      if (parseOffMarkerName(file.name) != null) _keyFiles.add(file);
      final parsed = KeyEnvelope.parseFileName(file.name);
      if (parsed == null) continue;
      _keyFiles.add(file);
      final (id, revision) = parsed;
      final known = latest[id];
      if (known == null || known.$1 < revision) {
        latest[id] = (revision, file.name);
      }
    }

    final envelopes = <KeyId, KeyEnvelope>{};
    for (final MapEntry(key: id, value: (revision, name)) in latest.entries) {
      try {
        final json = Codec.decode(await store.read(name));
        final envelope = KeyEnvelope.fromJson(json, revision: revision);
        if (envelope.keyId != id) continue;
        envelopes[id] = envelope;
        _stamps.observe(envelope.createdAt);
        _stamps.observe(envelope.revision);
      } on DamagedFile catch (error) {
        debugPrint('Key envelope $name ignored: $error');
      } on FormatException catch (error) {
        debugPrint('Key envelope $name ignored: $error');
      }
    }
    _envelopes = envelopes;

    KeyEnvelope? current;
    for (final envelope in envelopes.values) {
      if (current == null || _later(envelope, current)) current = envelope;
    }

    final AccountMode mode;
    if (current == null) {
      mode = const PlainMode();
    } else {
      final key = ring.byId(current.keyId);
      final offName = offMarkerName(current.keyId);
      if (key != null &&
          files.any((f) => f.name == offName) &&
          await _offMarkerValid(store, offName, ring, current)) {
        mode = const PlainMode();
      } else if (key != null) {
        mode = SealedMode(key);
      } else {
        mode = LockedMode(current);
      }
    }

    final stored = ring;
    if (mode is SealedMode) {
      if (ring.current?.id != mode.key.id) ring = ring.add(mode.key);
    } else if (mode is PlainMode && ring.current != null) {
      ring = ring.withoutCurrent();
    }
    if (!identical(ring, stored)) await _writeRing(ring);
    _ring = ring;
    _mode = mode;
    _update(
      (s) => s.copyWith(
        mode: () => switch (mode) {
          PlainMode() => ModeKind.plain,
          SealedMode() => ModeKind.sealed,
          LockedMode() => ModeKind.locked,
        },
      ),
    );
    return mode;
  }

  static bool _later(KeyEnvelope a, KeyEnvelope b) {
    if (a.createdAt != b.createdAt) return a.createdAt > b.createdAt;
    return a.keyId.text.compareTo(b.keyId.text) > 0;
  }

  Future<bool> _offMarkerValid(
    CloudStore store,
    String name,
    KeyRing ring,
    KeyEnvelope envelope,
  ) async {
    try {
      final bytes = await store.read(name);
      if (Seal.keyIdOf(bytes) != envelope.keyId) return false;
      final json = Codec.decode(
        CloudBlob.open(bytes, ring, name, kind: SealKind.off),
      );
      return json['keyId'] == envelope.keyId.text &&
          json['offAt'] is int &&
          (json['offAt']! as int) > envelope.createdAt;
    } on DamagedFile {
      return false;
    } on MissingKey {
      return false;
    }
  }

  /// Works out the mode now, outside a sync: Settings does it before
  /// switching on, so that a phone that has not synced yet never makes a
  /// second key for an account already encrypted. Throws [CloudFailure].
  Future<AccountMode> refresh() async {
    final store = await _account.store();
    if (store == null) {
      throw const CloudFailure(CloudFailureKind.signInNeeded);
    }
    return resolve(store, await store.list());
  }

  /// Checks the passphrase and makes a new key, its envelope and recovery
  /// code. Nothing is written. Throws [WeakPassphrase].
  Future<PendingKey> prepare(String passphrase) async {
    final (envelope, key, code) = await KeyEnvelope.create(
      Passphrase.strong(passphrase),
      stamp: _stamps.next(),
      kdf: _kdf,
    );
    return PendingKey._(envelope, key, code);
  }

  /// Switches encryption on with [pending]: writes the envelope (or keeps
  /// it for the next sync when offline), stores the key, then syncs.
  Future<void> commit(PendingKey pending) async {
    final account = await _accountOrThrow();
    CloudStore? written;
    if (pending.startOver) {
      written = await _commitStartOver(pending);
    } else {
      try {
        final store = await _account.store();
        if (store == null) {
          throw const CloudFailure(CloudFailureKind.signInNeeded);
        }
        await _writeEnvelope(store, pending.envelope);
        written = store;
      } on CloudFailure {
        await _settings.setPendingEnvelope(
          jsonEncode({
            'revision': pending.envelope.revision,
            'envelope': pending.envelope.toJson(),
          }),
        );
        _update((s) => s.copyWith(pending: true));
      }
    }
    await _writeRing((await _vault.read(account)).add(pending.key));
    if (written case final store?) {
      // Settings shows the new mode at once; the sync that follows
      // rewrites the files.
      try {
        await resolve(store, await store.list());
      } on CloudFailure {
        // The next sync resolves it.
      }
    }
    unawaited(onChanged?.call());
  }

  /// Opens the current envelope with [secret] on a locked phone, stores the
  /// key, then syncs. Throws [WrongSecret] and changes nothing when the
  /// secret does not open it; throws [CloudFailure] when the mode is not
  /// known yet and the cloud cannot be reached.
  Future<void> unlock(Secret secret) async {
    var mode = _mode;
    if (mode is! LockedMode) {
      final store = await _account.store();
      if (store == null) {
        throw const CloudFailure(CloudFailureKind.signInNeeded);
      }
      mode = await resolve(store, await store.list());
    }
    if (mode is! LockedMode) return;
    final key = await mode.envelope.unlock(secret, _kdf);
    await _writeRing((await _readRing()).add(key));
    _mode = SealedMode(key);
    _update((s) => s.copyWith(mode: () => ModeKind.sealed));
    unawaited(onChanged?.call());
  }

  /// Replaces the passphrase, checked with [current]: the passphrase or
  /// the recovery code. Writes a new revision of the envelope, then
  /// deletes the older ones. Throws [WrongSecret], [WeakPassphrase], or
  /// [CloudFailure] when offline; each changes nothing.
  Future<void> changePassphrase(Secret current, String passphrase) async {
    final next = Passphrase.strong(passphrase);
    await _change(current, (envelope, key) async {
      await _replaceEnvelope(
        await envelope.withPassphrase(
          key,
          next,
          revision: _stamps.next(),
          kdf: _kdf,
        ),
      );
    });
  }

  /// Replaces the recovery code, checked with the passphrase only, and
  /// returns the new code to show once. Throws as [changePassphrase].
  Future<RecoveryCode> newRecoveryCode(String passphrase) async {
    late RecoveryCode code;
    await _change(Passphrase(passphrase), (envelope, key) async {
      final (next, fresh) = await envelope.withNewRecoveryCode(
        key,
        revision: _stamps.next(),
        kdf: _kdf,
      );
      await _replaceEnvelope(next);
      code = fresh;
    });
    return code;
  }

  /// Switches encryption off for every phone, checked with the passphrase
  /// or the code: writes `off-K` sealed with K (data-model.md, OffMarker),
  /// then syncs, which rewrites every file plain. Throws as
  /// [changePassphrase].
  Future<void> switchOff(Secret secret) async {
    await _change(secret, (envelope, key) async {
      final store = _changeStore!;
      final name = offMarkerName(key.id);
      await store.write(
        name,
        CloudBlob.sealed(
          Codec.encode({'keyId': key.id.text, 'offAt': _stamps.next()}),
          key,
          name,
          kind: SealKind.off,
        ),
      );
      try {
        await resolve(store, await store.list());
      } on CloudFailure {
        // The next sync resolves it.
      }
    });
  }

  /// Checks [secret] against the current envelope and writes nothing, so a
  /// screen can refuse a wrong secret before asking for anything else.
  /// Throws [WrongSecret], or [CloudFailure] when offline.
  Future<void> checkSecret(Secret secret) async {
    await _open(secret);
  }

  CloudStore? _changeStore;

  /// Lists and resolves afresh, then opens the current envelope with
  /// [secret].
  Future<(CloudStore, KeyEnvelope, DataKey)> _open(Secret secret) async {
    final store = await _account.store();
    if (store == null) {
      throw const CloudFailure(CloudFailureKind.signInNeeded);
    }
    final mode = await resolve(store, await store.list());
    if (mode is! SealedMode) throw StateError('encryption is not on');
    final envelope = _envelopes[mode.key.id]!;
    final key = await envelope.unlock(secret, _kdf);
    if (key.id != mode.key.id) throw const WrongSecret();
    return (store, envelope, key);
  }

  /// Checks [secret] against the current envelope, read afresh, then runs
  /// [write].
  Future<void> _change(
    Secret secret,
    Future<void> Function(KeyEnvelope envelope, DataKey key) write,
  ) async {
    final (store, envelope, key) = await _open(secret);
    _changeStore = store;
    try {
      await write(envelope, key);
    } finally {
      _changeStore = null;
    }
    unawaited(onChanged?.call());
  }

  /// Writes [envelope], then deletes the older revisions of its key. A cut
  /// before the deletes leaves revisions that open the same key; the next
  /// sync deletes them.
  Future<void> _replaceEnvelope(KeyEnvelope envelope) async {
    final store = _changeStore!;
    await _writeEnvelope(store, envelope);
    _envelopes = {..._envelopes, envelope.keyId: envelope};
    final older = [
      for (final file in _keyFiles)
        if (KeyEnvelope.parseFileName(file.name) case (final id, final rev)
            when id == envelope.keyId && rev < envelope.revision)
          file.name,
    ];
    try {
      for (final name in older) {
        await store.delete(name);
      }
    } on CloudFailure catch (error) {
      debugPrint('Older envelope kept until the next sync: ${error.kind}');
    }
  }

  /// Makes a new key for an owner who has neither the passphrase nor the
  /// code (FR-009). Nothing is written until [commit], which needs a
  /// connection and deletes every file of the old keys. Throws
  /// [WeakPassphrase].
  Future<PendingKey> startOver(String passphrase) async {
    final (envelope, key, code) = await KeyEnvelope.create(
      Passphrase.strong(passphrase),
      stamp: _stamps.next(),
      kdf: _kdf,
    );
    return PendingKey._(envelope, key, code, startOver: true);
  }

  /// Writes the new envelope first, so that other phones stop writing with
  /// the old key, then deletes the photos, state files, envelopes and
  /// markers of every other key. Plain files stay: the next sync merges
  /// them. Throws [CloudFailure] before any change when offline.
  Future<CloudStore> _commitStartOver(PendingKey pending) async {
    final store = await _account.store();
    if (store == null) {
      throw const CloudFailure(CloudFailureKind.signInNeeded);
    }
    final files = await store.list();
    final photos = await store.listPhotos();
    await _writeEnvelope(store, pending.envelope);

    final keep = pending.key.id;
    bool old(KeyId? id) => id != null && id != keep;
    for (final photo in photos) {
      if (old(photo.keyId)) await store.deletePhoto(photo.photoId);
    }
    final keyFiles = <String>[];
    for (final file in files) {
      final envelope = KeyEnvelope.parseFileName(file.name);
      final marker = parseOffMarkerName(file.name);
      if (envelope != null || marker != null) {
        if (old(envelope?.$1 ?? marker)) keyFiles.add(file.name);
      } else if (old(file.keyId)) {
        await store.delete(file.name);
      }
    }
    for (final name in keyFiles) {
      await store.delete(name);
    }
    return store;
  }

  /// Forgets this phone's keys: the phone disconnects (FR-006).
  Future<void> forget() async {
    final account = await _settings.account();
    if (account != null) await _vault.clear(account);
    _ring = KeyRing.empty;
    _mode = null;
    _envelopes = {};
    _keyFiles = [];
    await _settings.setPendingEnvelope(null);
    await _settings.setRewriteLeft(0);
    _update((_) => const EncryptionStatus());
  }

  // ---------------------------------------------------------------------
  // The rewrite (data-model.md, "Rewrite"), used by SyncEngine and
  // PhotoSync.

  /// `<keyId>` or `plain`: the form files take in the current mode.
  String get form => switch (_mode) {
    SealedMode(:final key) => key.id.text,
    _ => 'plain',
  };

  /// True when a file whose `k` is [keyId] is not in the current form.
  bool outOfForm(KeyId? keyId) => switch (_mode) {
    SealedMode(:final key) => keyId != key.id,
    PlainMode() => keyId != null,
    _ => false,
  };

  /// The state file blob in the current form.
  CloudBlob stateBlob(CompressedBlob blob, String name) => switch (_mode) {
    SealedMode(:final key) => CloudBlob.sealed(blob, key, name),
    PlainMode() => CloudBlob.plain(blob),
    _ => throw StateError('nothing is written while locked'),
  };

  /// The photo blob in the current form.
  CloudPhotoBlob photoBlob(CompressedPhoto photo, String photoId) =>
      switch (_mode) {
        SealedMode(:final key) => CloudPhotoBlob.sealed(photo, key, photoId),
        PlainMode() => CloudPhotoBlob.plain(photo),
        _ => throw StateError('nothing is written while locked'),
      };

  /// True when this phone can open a file whose `k` is [keyId].
  bool canOpen(KeyId? keyId) => keyId == null || _ring.byId(keyId) != null;

  /// Deletes the envelopes and markers the mode no longer needs, and drops
  /// the keys no file uses (data-model.md, Rewrite.envelopes and
  /// Rewrite.keyRing). [stateFiles] and [photos] are the listing after
  /// this sync's own changes; [photos] is null when not listed.
  Future<void> tidy(
    CloudStore store,
    List<CloudFile> stateFiles,
    List<CloudPhoto>? photos,
  ) async {
    final mode = _mode;
    final used = <KeyId>{
      for (final f in stateFiles) ?f.keyId,
      if (photos != null)
        for (final p in photos) ?p.keyId,
    };
    final currentId = switch (mode) {
      SealedMode(:final key) => key.id,
      _ => null,
    };
    final latestPlainKey = mode is PlainMode ? _latestEnvelope()?.keyId : null;

    for (final file in [..._keyFiles]) {
      final envelopeId = KeyEnvelope.parseFileName(file.name);
      final markerId = parseOffMarkerName(file.name);
      final id = envelopeId?.$1 ?? markerId!;
      var delete = false;
      if (mode is SealedMode) {
        // Other keys go; so do older revisions of the current key.
        delete =
            id != currentId ||
            (envelopeId != null && envelopeId.$2 < _envelopes[id]!.revision);
      } else if (mode is PlainMode && envelopeId != null) {
        // Off markers stay, so that a late revision of the envelope never
        // switches encryption back on; they go when a new key is made.
        // The envelope goes once nothing is sealed with its key.
        delete = id != latestPlainKey || (photos != null && !used.contains(id));
      }
      if (!delete) continue;
      await store.delete(file.name);
      _keyFiles.remove(file);
      if (envelopeId != null &&
          _envelopes[id]?.revision == envelopeId.$2 &&
          mode is PlainMode) {
        _envelopes.remove(id);
      }
    }

    if (photos == null || _stateLeft != 0 || _photosLeft != 0) return;
    final named = <KeyId>{
      ...used,
      for (final f in _keyFiles)
        KeyEnvelope.parseFileName(f.name)?.$1 ?? parseOffMarkerName(f.name)!,
    };
    var ring = _ring;
    for (final key in _ring.keys) {
      if (key.id != currentId && !named.contains(key.id)) {
        ring = ring.drop(key.id);
      }
    }
    if (ring.keys.length != _ring.keys.length) await _writeRing(ring);
  }

  KeyEnvelope? _latestEnvelope() {
    KeyEnvelope? current;
    for (final envelope in _envelopes.values) {
      if (current == null || _later(envelope, current)) current = envelope;
    }
    return current;
  }

  /// State files still out of form after the engine's pass.
  Future<void> reportStateLeft(int left) async {
    _stateLeft = left;
    await _publishLeft();
  }

  /// Photos still out of form after a photo pass.
  Future<void> reportPhotosLeft(int left, {bool waitingForWifi = false}) async {
    _photosLeft = left;
    _update(
      (s) => s.copyWith(photosWaitingForWifi: waitingForWifi && left > 0),
    );
    await _publishLeft();
  }

  Future<void> _publishLeft() async {
    final left = _stateLeft + _photosLeft;
    await _settings.setRewriteLeft(left);
    _update((s) => s.copyWith(rewriteLeft: left));
  }

  /// The phone uploaded its own state: it is no longer a fresh install.
  void markRestored() => _update((s) => s.copyWith(restored: true));
}
