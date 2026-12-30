import 'dart:io';

import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_vault.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/photo_store.dart';
import 'package:whereisthat/data/thumbnailer.dart';
import 'package:whereisthat/sync/device.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import 'jpeg.dart';

/// Camera and gallery that answer at once, as told by the test.
class FakePhotoSource implements PhotoSource {
  PickedPhoto? nextPhoto = const PickedPhoto('/fake/camera.jpg');
  PickedPhoto? lostPhoto;
  bool cameraMissing = false;
  int cameraCalls = 0;
  int galleryCalls = 0;

  @override
  Future<PickedPhoto?> takePhoto() async {
    cameraCalls++;
    if (cameraMissing) throw const PhotoSourceUnavailable('no camera app');
    return nextPhoto;
  }

  @override
  Future<PickedPhoto?> pickFromGallery() async {
    galleryCalls++;
    return nextPhoto;
  }

  @override
  Future<PickedPhoto?> retrieveLost() async {
    final photo = lostPhoto;
    lostPhoto = null;
    return photo;
  }
}

/// Copies the source as its own thumbnail; fails on demand after writing
/// part of the file, like a full disk would.
class CopyThumbnailer implements Thumbnailer {
  bool fail = false;

  @override
  Future<void> make(String sourcePath, String targetPath) async {
    if (fail) {
      await File(targetPath).writeAsString('partial');
      throw const FileSystemException('No space left on device');
    }
    await File(sourcePath).copy(targetPath);
  }
}

/// Keeps photo names in memory: for widget tests, where real file
/// operations would never finish under the test clock.
class MemoryPhotoStore implements PhotoStore {
  final saved = <String>{};
  bool fail = false;
  int _next = 0;

  @override
  Future<String> save(String sourcePath) async {
    if (fail) throw const RecordFailure('No space left on device');
    final name = 'photo${_next++}.jpg';
    saved.add(name);
    return name;
  }

  @override
  Future<String> saveCopy(String photoId, List<int> bytes) async {
    if (fail) throw const RecordFailure('No space left on device');
    final name = '$photoId.jpg';
    saved.add(name);
    return name;
  }

  @override
  Future<String> saveImported(String photoId, File staged, String ext) async {
    if (fail) throw const RecordFailure('No space left on device');
    final name = '$photoId$ext';
    saved.add(name);
    return name;
  }

  @override
  File photo(String photoFile) => File('/memory/photos/$photoFile');

  @override
  File thumbnail(String photoFile) => File('/memory/thumbs/$photoFile');

  @override
  Future<void> remove(String photoFile) async => saved.remove(photoFile);

  @override
  Future<void> removeAllExcept(Set<String> keep) async =>
      saved.retainWhere(keep.contains);
}

/// A clock that moves forward one second each time it is read.
class TickingClock {
  TickingClock([DateTime? start])
    : _now = start ?? DateTime.utc(2026, 12, 21, 12);

  DateTime _now;

  DateTime call() => _now = _now.add(const Duration(seconds: 1));
}

/// Returns a small JPEG-shaped copy for each photo and records each call;
/// the original is only read.
class FakeCompressor implements PhotoCompressor {
  final compressed = <String>[];
  bool fail = false;

  @override
  Future<CompressedPhoto> compress(File original) async {
    if (fail) throw const DamagedPhoto('the photo could not be compressed');
    // MemoryPhotoStore files do not exist: widget tests never touch disk.
    final bytes = original.path.startsWith('/memory/')
        ? original.path.codeUnits
        : await original.readAsBytes();
    compressed.add(original.path);
    return CompressedPhoto.fromJpeg(
      fakeJpeg(1600, 1200, seed: Object.hashAll(bytes.take(64))),
    );
  }
}

/// A phone on home Wi-Fi with plenty of space, unless told otherwise.
class FakeDevice implements Device {
  bool unmetered = true;
  int free = 10 << 30;

  @override
  Future<bool> isUnmetered() async => unmetered;

  @override
  Future<int> freeBytes() async => free;
}

/// The key vault in memory. [failReads] makes every read fail, as a
/// broken Keystore would; the stored rings are kept.
class FakeKeyVault implements KeyVault {
  final rings = <String, KeyRing>{};
  bool failReads = false;

  /// Every ring written, in order.
  final writes = <(String, KeyRing)>[];

  @override
  Future<KeyRing> read(String account) async =>
      failReads ? KeyRing.empty : rings[account] ?? KeyRing.empty;

  @override
  Future<void> write(String account, KeyRing ring) async {
    rings[account] = ring;
    writes.add((account, ring));
  }

  @override
  Future<void> clear(String account) async => rings.remove(account);
}
