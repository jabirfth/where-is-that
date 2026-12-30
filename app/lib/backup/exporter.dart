import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../crypto/data_key.dart';
import '../crypto/kdf.dart';
import '../crypto/secret.dart';
import '../data/photo_store.dart';
import '../sync/apart.dart';
import '../sync/codec.dart';
import '../sync/device.dart';
import '../sync/photo_codec.dart';
import '../sync/snapshot.dart';
import '../sync/sync_state.dart';
import 'export_format.dart';

/// Free space kept aside beyond what an export or import needs, as for
/// photo backup.
const spaceMargin = 50 << 20;

/// The phone lacks the space to make the file or import it.
class NotEnoughSpace implements Exception {
  const NotEnoughSpace({required this.needed, required this.free});

  final int needed;
  final int free;

  @override
  String toString() => 'NotEnoughSpace(needed $needed, free $free)';
}

/// The owner cancelled the export; no file is left.
class ExportCancelled implements Exception {
  const ExportCancelled();

  @override
  String toString() => 'ExportCancelled';
}

/// Lets the owner stop a running export.
class CancelToken {
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// A photo the export would hold.
typedef PlannedPhoto = ({String photoId, File file, bool isCopy});

/// What an export would hold, for the summary (FR-003); reads only.
final class ExportPlan {
  const ExportPlan({
    required this.choice,
    required this.records,
    required this.photos,
    required this.missingPhotos,
    required this.estimatedBytes,
  });

  final PhotoChoice choice;
  final Snapshot records;
  final List<PlannedPhoto> photos;

  /// Live items whose photo is not on this phone.
  final int missingPhotos;

  /// Approximate size of the file (research.md, "Photo choice").
  final int estimatedBytes;

  int get items => records.items.values.where((i) => !i.deleted).length;
  int get places => records.places.values.where((p) => !p.deleted).length;
  int get photoCount => photos.length;

  /// Nothing to export: no item yet (US1-5).
  bool get isEmpty => items == 0;

  /// Space the export needs while it runs: the file, plus the compressed
  /// photos staged before the Data entry is written, plus the margin.
  int get neededBytes =>
      estimatedBytes +
      (choice == PhotoChoice.compressed
          ? photos.where((p) => !p.isCopy).length * Exporter.compressedGuess
          : 0) +
      spaceMargin;
}

/// Makes an export from the local data (US1). Works offline and without an
/// account: it reads only the database and the photo store (FR-002).
class Exporter {
  Exporter(
    this._state,
    this._photos,
    this._compressor,
    this._device,
    this._cache, {
    required this._kdf,
    this._now = DateTime.now,
  });

  final SyncState _state;
  final PhotoStore _photos;
  final PhotoCompressor _compressor;
  final Device _device;
  final Directory _cache;
  final Kdf _kdf;
  final DateTime Function() _now;

  /// Estimated size of a photo still to compress (research.md).
  static const compressedGuess = 300 * 1024;

  Directory get _exports => Directory(p.join(_cache.path, 'exports'));

  /// Counts and estimated size for the summary.
  Future<ExportPlan> plan(PhotoChoice choice) async {
    final records = await _state.exportForFile();
    final photos = <PlannedPhoto>[];
    var missing = 0;
    var photoBytes = 0;
    final seen = <String>{};
    for (final photo in await _state.livePhotos()) {
      if (!seen.add(photo.photoId)) continue;
      final name = photo.photoFile;
      final file = name == null ? null : _photos.photo(name);
      if (file == null ||
          !PhotoInfo.isValidId(photo.photoId) ||
          !await file.exists()) {
        missing++;
        continue;
      }
      photos.add((photoId: photo.photoId, file: file, isCopy: photo.isCopy));
      photoBytes += choice == PhotoChoice.original || photo.isCopy
          ? await file.length()
          : compressedGuess;
    }
    final dataBytes = await _dataSizeApart(records);
    return ExportPlan(
      choice: choice,
      records: records,
      photos: photos,
      missingPhotos: missing,
      estimatedBytes: dataBytes + photoBytes + 64 * (photos.length + 3),
    );
  }

  static Future<int> _dataSizeApart(Snapshot records) => runApart(
    () => Codec.encode({
      'places': [for (final p in records.places.values) p.toJson()],
      'items': [for (final i in records.items.values) i.toJson()],
    }).bytes.length,
  );

  /// Writes the file and returns it once complete. Reports progress as
  /// `done/total`. Throws [NotEnoughSpace], [ExportCancelled],
  /// [WeakPassphrase], or the failure that stopped it; never leaves a
  /// partial file (FR-007). The passphrase is not kept.
  Future<File> run(
    ExportPlan plan, {
    String? passphrase,
    void Function(int done, int total)? progress,
    CancelToken? cancel,
  }) async {
    final secret = passphrase == null ? null : Passphrase.strong(passphrase);
    final free = await _device.freeBytes();
    if (free < plan.neededBytes) {
      throw NotEnoughSpace(needed: plan.neededBytes, free: free);
    }
    final madeAt = _now();
    final total = plan.photos.length * 2 + 2;
    var done = 0;
    void step() => progress?.call(++done, total);
    void check() {
      if (cancel?.cancelled ?? false) throw const ExportCancelled();
    }

    await _exports.create(recursive: true);
    final partialName = '.partial-${const Uuid().v4()}';
    final partial = File(p.join(_exports.path, partialName));
    final staging = Directory(p.join(_exports.path, '$partialName.photos'));
    ExportWriter? writer;
    try {
      ExportProtection? protection;
      DataKey? key;
      if (secret != null) {
        (protection, key) = await ExportProtection.create(secret, _kdf);
      }
      step();

      // Pass 1: every photo is sized and hashed, and compressed into the
      // staging folder when asked, since the Data entry lists them first.
      final ready = <(PhotoInfo, File)>[];
      var missing = plan.missingPhotos;
      for (final photo in plan.photos) {
        check();
        final staged = await _prepare(plan.choice, photo, staging);
        if (staged == null) {
          missing++;
        } else {
          ready.add(staged);
        }
        step();
      }
      check();

      writer = ExportWriter(
        partial,
        ExportHeader(
          format: ExportHeader.currentFormat,
          madeAt: madeAt.toUtc().millisecondsSinceEpoch,
          appVersion: exportAppVersion,
          photos: plan.choice,
          protection: protection,
        ),
        key: key,
      );
      await writer.writeData(
        ExportData(
          records: plan.records,
          photos: [for (final (info, _) in ready) info],
          missingPhotos: missing,
        ),
      );
      for (final (info, file) in ready) {
        check();
        await writer.writePhoto(info.id, await file.readAsBytes());
        step();
      }
      // Photos left out are not written: the progress still ends at total.
      done = total - 1;
      check();
      await writer.finish();
      final finished = await partial.rename(await _finalPath(madeAt));
      step();
      return finished;
    } on Object {
      await writer?.abort();
      await _delete(partial);
      rethrow;
    } finally {
      await _delete(staging);
    }
  }

  /// The photo's listing and the file holding its exported bytes; null
  /// when its file has gone since the plan.
  Future<(PhotoInfo, File)?> _prepare(
    PhotoChoice choice,
    PlannedPhoto photo,
    Directory staging,
  ) async {
    if (!await photo.file.exists()) return null;
    if (choice == PhotoChoice.original || photo.isCopy) {
      // A cloud copy is already compressed: copied as it is.
      final (size, hash) = await _sizeAndHash(photo.file);
      final ext = choice == PhotoChoice.compressed
          ? '.jpg'
          : _extensionOf(photo.file);
      return (
        PhotoInfo(id: photo.photoId, size: size, sha256: hash, ext: ext),
        photo.file,
      );
    }
    final compressed = await _compressor.compress(photo.file);
    await staging.create(recursive: true);
    final staged = File(p.join(staging.path, '${photo.photoId}.jpg'));
    await staged.writeAsBytes(compressed.bytes, flush: true);
    return (
      PhotoInfo(
        id: photo.photoId,
        size: compressed.bytes.length,
        sha256: compressed.sha256,
        ext: '.jpg',
      ),
      staged,
    );
  }

  static Future<(int, String)> _sizeAndHash(File file) async {
    final sink = _DigestSink();
    final input = sha256.startChunkedConversion(sink);
    var size = 0;
    await for (final chunk in file.openRead()) {
      size += chunk.length;
      input.add(chunk);
    }
    input.close();
    return (size, sink.value.toString());
  }

  static String _extensionOf(File file) {
    final ext = p.extension(file.path).toLowerCase();
    return RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ext) ? ext : '.jpg';
  }

  /// `where-is-that-YYYY-MM-DD.wit`, with `-2` and so on if it exists.
  Future<String> _finalPath(DateTime madeAt) async {
    final local = madeAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final stem =
        'where-is-that-${local.year}-${two(local.month)}-${two(local.day)}';
    var candidate = File(p.join(_exports.path, '$stem.wit'));
    for (var n = 2; await candidate.exists(); n++) {
      candidate = File(p.join(_exports.path, '$stem-$n.wit'));
    }
    return candidate.path;
  }

  static Future<void> _delete(FileSystemEntity entity) async {
    try {
      await entity.delete(recursive: true);
    } on FileSystemException {
      // Never made, or gone already.
    }
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
