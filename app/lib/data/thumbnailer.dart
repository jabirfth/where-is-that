import 'package:flutter_image_compress/flutter_image_compress.dart';

abstract interface class Thumbnailer {
  /// Writes a small JPEG of the image at [sourcePath] to [targetPath], which
  /// must end in `.jpg`. Throws when the image cannot be read.
  Future<void> make(String sourcePath, String targetPath);
}

class JpegThumbnailer implements Thumbnailer {
  const JpegThumbnailer();

  static const longestSide = 320;
  static const quality = 80;

  @override
  Future<void> make(String sourcePath, String targetPath) async {
    final result = await FlutterImageCompress.compressAndGetFile(
      sourcePath,
      targetPath,
      minWidth: longestSide,
      minHeight: longestSide,
      quality: quality,
    );
    if (result == null) {
      throw StateError('No thumbnail could be made from $sourcePath');
    }
  }
}
