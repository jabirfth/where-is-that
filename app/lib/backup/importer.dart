import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../crypto/data_key.dart';
import '../crypto/kdf.dart';
import '../crypto/secret.dart';
import '../data/photo_store.dart';
import '../sync/apart.dart';
import '../sync/device.dart';
import '../sync/merge.dart';
import '../sync/snapshot.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_state.dart';
import 'export_format.dart';
import 'exporter.dart' show NotEnoughSpace, spaceMargin;

/// What a picked file holds, for the summary (data-model.md, "Import
/// summary"). A protected file read without its passphrase shows only its
/// header: [data] is null.
final class ImportPlan {
  const ImportPlan({
    required this.file,
    required this.header,
    required this.data,
    required this.onBoth,
    required this.phoneHasData,
    this.key,
  });

  final File file;
  final ExportHeader header;
  final ExportData? data;

  /// Items and places both in the file and on this phone: for those, the
  /// most recent change wins (US2-3).
  final int onBoth;

  /// The phone holds live items or places.
  final bool phoneHasData;

  /// The file key once unlocked, so that pass 2 needs no passphrase.
  final DataKey? key;

  bool get locked => data == null;
  int get items => data?.liveItems ?? 0;
  int get places => data?.livePlaces ?? 0;
  int get photos => data?.photos.length ?? 0;
}

/// What an import changed.
final class ImportResult {
  const ImportResult({required this.added, required this.changed});

  /// Items and places new to this phone.
  final int added;

  /// Items and places this phone had, changed by the file.
  final int changed;
}

/// Reads and applies an export (US2, US6), all or nothing: until the whole
/// file is checked nothing changes, and a failure afterwards undoes what
/// was done (FR-011).
class Importer {
  Importer(
    this._state,
    this._photos,
    this._engine,
    this._device,
    this._cache, {
    required this._kdf,
  });

  final SyncState _state;
  final PhotoStore _photos;
  final SyncEngine _engine;
  final Device _device;
  final Directory _cache;
  final Kdf _kdf;

  Directory get _imports => Directory(p.join(_cache.path, 'imports'));

  /// Pass 1: the header and the Data entry. Throws [NotAnExport],
  /// [NewerExport], [DamagedExport], and [WrongSecret] for a wrong
  /// passphrase, which the owner may correct. Changes nothing.
  Future<ImportPlan> read(File file, {Passphrase? passphrase}) async {
    final ExportReader reader;
    try {
      reader = await ExportReader.open(file);
    } on Object {
      await discard(file);
      rethrow;
    }
    // A damaged file is of no further use; a wrong passphrase may be
    // corrected, so the file stays for that.
    var damaged = false;
    try {
      if (reader.header.isProtected && passphrase == null) {
        return ImportPlan(
          file: file,
          header: reader.header,
          data: null,
          onBoth: 0,
          phoneHasData: await _phoneHasData(),
        );
      }
      if (passphrase != null) await reader.unlock(passphrase, _kdf);
      final ExportData data;
      try {
        data = await reader.readData();
      } on Object {
        damaged = true;
        rethrow;
      }
      final local = await _state.exportForFile();
      return ImportPlan(
        file: file,
        header: reader.header,
        data: data,
        onBoth: _onBoth(local, data.records),
        phoneHasData: _hasLive(local),
        key: reader.key,
      );
    } finally {
      await reader.close();
      if (damaged) await discard(file);
    }
  }

  Future<bool> _phoneHasData() async => _hasLive(await _state.exportForFile());

  static bool _hasLive(Snapshot s) =>
      s.items.values.any((i) => !i.deleted) ||
      s.places.values.any((p) => !p.deleted);

  static int _onBoth(Snapshot local, Snapshot file) =>
      file.items.keys.where(local.items.containsKey).length +
      file.places.keys.where(local.places.containsKey).length;

  /// Pass 2, all or nothing (FR-011): checks the whole file while staging
  /// the photos this phone lacks, stores them, then merges and applies the
  /// records in one transaction while no sync runs. Throws
  /// [DamagedExport] or [NotEnoughSpace]; on any throw the phone is as it
  /// was. The picked copy and the staged photos are deleted either way.
  Future<ImportResult> apply(
    ImportPlan plan, {
    void Function(int done, int total)? progress,
  }) async {
    final stored = <String, String>{};
    try {
      final size = await plan.file.length();
      final needed = 2 * size + spaceMargin;
      final free = await _device.freeBytes();
      if (free < needed) throw NotEnoughSpace(needed: needed, free: free);

      final reader = await ExportReader.open(plan.file);
      final List<(PhotoInfo, File)> staged;
      final ExportData data;
      try {
        final key = plan.key;
        if (key != null) reader.unlockWithKey(key);
        if (reader.isLocked) throw StateError('read the file unlocked first');
        data = await reader.readData();
        staged = await _stage(reader, data, plan, progress);
      } finally {
        await reader.close();
      }

      // The whole file has passed: only now does anything change.
      final total = 2 * data.photos.length + 1;
      var done = data.photos.length;
      for (final (info, file) in staged) {
        stored[info.id] = await _photos.saveImported(info.id, file, info.ext);
        progress?.call(++done, total);
      }
      final result = await _engine.exclusive(() async {
        final local = await _state.export('import');
        final merged = await _mergeApart(local, data.records);
        await _state.applyImport(merged, stored);
        return _compare(local, merged);
      });
      progress?.call(total, total);
      return result;
    } on Object {
      // Not referenced by any item: removing them leaves the phone as it
      // was. Should the app stop first, the start-up clean-up does it.
      for (final photoFile in stored.values) {
        await _photos.remove(photoFile);
      }
      rethrow;
    } finally {
      await discard(plan.file);
    }
  }

  /// Checks every photo and the End entry; stages the photos whose item
  /// has no local photo file. Stops at the first problem.
  Future<List<(PhotoInfo, File)>> _stage(
    ExportReader reader,
    ExportData data,
    ImportPlan plan,
    void Function(int done, int total)? progress,
  ) async {
    final have = await _state.photoIdsWithFile();
    final infos = {for (final info in data.photos) info.id: info};
    final total = 2 * data.photos.length + 1;
    var done = 0;
    final staged = <(PhotoInfo, File)>[];
    await _imports.create(recursive: true);
    await for (final (id, bytes) in reader.photos()) {
      if (!have.contains(id)) {
        final file = File(p.join(_imports.path, '$id.tmp'));
        await file.writeAsBytes(bytes, flush: true);
        staged.add((infos[id]!, file));
      }
      progress?.call(++done, total);
    }
    return staged;
  }

  static Future<Snapshot> _mergeApart(Snapshot local, Snapshot file) =>
      runApart(
        () => merge(
          [local, file],
          device: local.device,
          writtenAt: local.writtenAt,
        ),
      );

  static ImportResult _compare(Snapshot local, Snapshot merged) {
    var added = 0;
    var changed = 0;
    void count<T>(
      Map<String, T> before,
      Map<String, T> after,
      bool Function(T) live,
    ) {
      for (final MapEntry(key: id, value: record) in after.entries) {
        final old = before[id];
        if (old == null) {
          if (live(record)) added++;
        } else if (old != record) {
          changed++;
        }
      }
    }

    count<ItemRecord>(local.items, merged.items, (r) => !r.deleted);
    count<PlaceRecord>(local.places, merged.places, (r) => !r.deleted);
    return ImportResult(added: added, changed: changed);
  }

  /// Deletes [file] when it is a copy in the app's cache, such as the one
  /// the file picker made, and empties the staging folder. Never throws.
  Future<void> discard(File file) async {
    if (p.isWithin(_cache.path, file.path)) {
      try {
        await file.delete();
      } on FileSystemException {
        // Gone already.
      }
    }
    try {
      if (await _imports.exists()) await _imports.delete(recursive: true);
    } on FileSystemException {
      // The start-up clean-up tries again.
    }
  }
}
