import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'thumbnailer.dart';

/// An item could not be recorded; nothing was kept.
class RecordFailure implements Exception {
  const RecordFailure(this.cause);

  final Object cause;

  @override
  String toString() => 'RecordFailure: $cause';
}

/// The app's own copies of item photos, and their thumbnails.
abstract interface class PhotoStore {
  /// Copies the photo at [sourcePath] and makes its thumbnail. Returns the
  /// photo's file name. Throws [RecordFailure] and leaves no file on error.
  Future<String> save(String sourcePath);

  /// Keeps a photo fetched from the cloud as `<photoId>.jpg`, with its
  /// thumbnail. Returns the file name. Throws [RecordFailure] and leaves no
  /// file on error.
  Future<String> saveCopy(String photoId, List<int> bytes);

  /// Moves [staged], a photo checked by an import, into the store as
  /// `<photoId><ext>`, with its thumbnail. Returns the file name. Throws
  /// [RecordFailure] and leaves no file on error, [staged] included.
  Future<String> saveImported(String photoId, File staged, String ext);

  File photo(String photoFile);
  File thumbnail(String photoFile);

  /// Removes a photo and its thumbnail; does nothing if they are gone.
  Future<void> remove(String photoFile);

  /// Removes every photo, thumbnail and temporary file not in [keep].
  Future<void> removeAllExcept(Set<String> keep);
}

/// Stores photos in `<root>/photos/<id>.<ext>` and thumbnails in
/// `<root>/thumbs/<id>.jpg`. Files are written under temporary names and
/// renamed only when both are complete.
class FilePhotoStore implements PhotoStore {
  FilePhotoStore(this.root, this.thumbnailer, {String Function()? newId})
    : _newId = newId ?? (() => const Uuid().v4());

  final Directory root;
  final Thumbnailer thumbnailer;
  final String Function() _newId;

  Directory get _photos => Directory(p.join(root.path, 'photos'));
  Directory get _thumbs => Directory(p.join(root.path, 'thumbs'));

  @override
  File photo(String photoFile) => File(p.join(_photos.path, photoFile));

  @override
  File thumbnail(String photoFile) => File(
    p.join(_thumbs.path, '${p.basenameWithoutExtension(photoFile)}.jpg'),
  );

  @override
  Future<String> save(String sourcePath) async {
    final id = _newId();
    final extension = p.extension(sourcePath).toLowerCase();
    return _keep(
      id,
      '$id${extension.isEmpty ? '.jpg' : extension}',
      (temp) => File(sourcePath).copy(temp.path),
    );
  }

  @override
  Future<String> saveCopy(String photoId, List<int> bytes) => _keep(
    photoId,
    '$photoId.jpg',
    (temp) => temp.writeAsBytes(bytes, flush: true),
  );

  @override
  Future<String> saveImported(String photoId, File staged, String ext) async {
    try {
      return await _keep(photoId, '$photoId$ext', (temp) async {
        try {
          await staged.rename(temp.path);
        } on FileSystemException {
          // Another file system: copy, then remove the staged file.
          await staged.copy(temp.path);
          await _deleteIfPresent(staged);
        }
      });
    } finally {
      await _deleteIfPresent(staged);
    }
  }

  /// Writes the photo with [write] and its thumbnail under temporary
  /// names, and renames them only when both are complete.
  Future<String> _keep(
    String id,
    String photoFile,
    Future<void> Function(File temp) write,
  ) async {
    final photoTemp = File('${photo(photoFile).path}.tmp');
    final thumbTemp = File(p.join(_thumbs.path, '$id.tmp.jpg'));
    try {
      await _photos.create(recursive: true);
      await _thumbs.create(recursive: true);
      await write(photoTemp);
      await thumbnailer.make(photoTemp.path, thumbTemp.path);
      await thumbTemp.rename(thumbnail(photoFile).path);
      await photoTemp.rename(photo(photoFile).path);
      return photoFile;
    } on Object catch (error) {
      for (final file in [
        photoTemp,
        thumbTemp,
        photo(photoFile),
        thumbnail(photoFile),
      ]) {
        await _deleteIfPresent(file);
      }
      throw RecordFailure(error);
    }
  }

  @override
  Future<void> remove(String photoFile) async {
    await _deleteIfPresent(photo(photoFile));
    await _deleteIfPresent(thumbnail(photoFile));
  }

  @override
  Future<void> removeAllExcept(Set<String> keep) async {
    final keepThumbs = {
      for (final name in keep) p.basename(thumbnail(name).path),
    };
    for (final (dir, kept) in [(_photos, keep), (_thumbs, keepThumbs)]) {
      if (!await dir.exists()) continue;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        // Temporary files are never in the kept sets, so they go too.
        if (!kept.contains(name)) await _deleteIfPresent(entity);
      }
    }
  }

  static Future<void> _deleteIfPresent(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }
}
