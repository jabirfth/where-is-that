import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import '../crypto/data_key.dart';
import '../crypto/seal.dart';

/// The longest side of a photo in the cloud, in pixels.
const maxPhotoSide = 1600;

/// JPEG quality of a photo in the cloud.
const photoQuality = 80;

/// The bytes are not a whole JPEG.
class DamagedPhoto implements Exception {
  const DamagedPhoto(this.reason);

  final String reason;

  @override
  String toString() => 'DamagedPhoto: $reason';
}

/// The JPEG is larger than [maxPhotoSide]: it was not compressed.
class OversizedPhoto implements Exception {
  const OversizedPhoto(this.width, this.height);

  final int width;
  final int height;

  @override
  String toString() => 'OversizedPhoto: $width × $height';
}

/// A photo ready for the cloud: a whole JPEG within [maxPhotoSide]. The
/// cloud interface accepts only this type, so no photo can be uploaded
/// uncompressed (FR-004).
final class CompressedPhoto {
  CompressedPhoto._(this.bytes, this.sha256, this.width, this.height);

  /// Checks [bytes] and computes their hash. Throws [DamagedPhoto] or
  /// [OversizedPhoto].
  factory CompressedPhoto.fromJpeg(Uint8List bytes) {
    final (width, height) = jpegSize(bytes);
    if (width > maxPhotoSide || height > maxPhotoSide) {
      throw OversizedPhoto(width, height);
    }
    return CompressedPhoto._(bytes, _hash(bytes), width, height);
  }

  final Uint8List bytes;

  /// Hex SHA-256 of [bytes], stored with the cloud copy.
  final String sha256;
  final int width;
  final int height;
}

String _hash(List<int> bytes) => sha256.convert(bytes).toString();

/// What `CloudStore.writePhoto` accepts: a [CompressedPhoto], plain or
/// sealed (specs/006-cloud-encryption).
final class CloudPhotoBlob {
  CloudPhotoBlob._(this.photo, this.bytes, this.keyId);

  factory CloudPhotoBlob.plain(CompressedPhoto photo) =>
      CloudPhotoBlob._(photo, photo.bytes, null);

  /// The JPEG sealed with [key]; its photo ID is the associated name.
  factory CloudPhotoBlob.sealed(
    CompressedPhoto photo,
    DataKey key,
    String photoId,
  ) => CloudPhotoBlob._(
    photo,
    Seal.seal(photo.bytes, key, SealKind.photo, photoId),
    key.id,
  );

  final CompressedPhoto photo;
  final Uint8List bytes;

  /// The sealing key; null when plain.
  final KeyId? keyId;

  /// Stored with a plain copy only: a sealed copy is checked by its tag.
  String? get sha256 => keyId == null ? photo.sha256 : null;

  /// The JPEG of a stored photo, plain or sealed. Throws [MissingKey] when
  /// [ring] lacks the key, [DamagedPhoto] when a seal fails its check.
  static Uint8List open(Uint8List stored, KeyRing ring, String photoId) {
    if (!Seal.isSealed(stored)) return stored;
    try {
      return Seal.open(stored, ring, SealKind.photo, photoId);
    } on DamagedSeal catch (error) {
      throw DamagedPhoto(error.reason);
    }
  }
}

/// Checks of a photo fetched from the cloud (FR-011).
abstract final class PhotoCheck {
  /// True when [bytes] hash to [expectedSha256] and form a whole JPEG.
  static bool isUsable(Uint8List bytes, String expectedSha256) {
    if (_hash(bytes) != expectedSha256) return false;
    return isWholeJpeg(bytes);
  }

  /// True when [bytes] form a whole JPEG; used for opened sealed photos,
  /// whose tag already proved them intact.
  static bool isWholeJpeg(Uint8List bytes) {
    try {
      jpegSize(bytes);
      return true;
    } on DamagedPhoto {
      return false;
    }
  }
}

/// Width and height from the frame header of a JPEG. Throws [DamagedPhoto]
/// unless the bytes start and end like a JPEG and hold a frame header.
(int, int) jpegSize(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
    throw const DamagedPhoto('no start of image');
  }
  if (bytes[bytes.length - 2] != 0xFF || bytes[bytes.length - 1] != 0xD9) {
    throw const DamagedPhoto('no end of image');
  }
  var i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] != 0xFF) throw const DamagedPhoto('bad marker');
    final marker = bytes[i + 1];
    if (marker == 0xFF) {
      i++; // Fill byte.
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) break; // End, or start of scan.
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    if (length < 2 || i + 2 + length > bytes.length) {
      throw const DamagedPhoto('bad segment length');
    }
    // Frame headers: SOF0 to SOF15, except DHT (C4), JPG (C8) and DAC (CC).
    final isFrame =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isFrame) {
      if (length < 7) throw const DamagedPhoto('short frame header');
      final height = (bytes[i + 5] << 8) | bytes[i + 6];
      final width = (bytes[i + 7] << 8) | bytes[i + 8];
      if (width == 0 || height == 0) {
        throw const DamagedPhoto('empty frame');
      }
      return (width, height);
    }
    i += 2 + length;
  }
  throw const DamagedPhoto('no frame header');
}

/// What to ask the compression plugin for a [width] × [height] original.
///
/// The plugin scales so that the *short* side reaches `minSide`, after
/// decoding at 1/`inSampleSize` (research.md, "Compressing a photo").
({int minSide, int inSampleSize}) compressionTarget(int width, int height) {
  final long = width > height ? width : height;
  final short = width > height ? height : width;
  if (long <= maxPhotoSide) return (minSide: short, inSampleSize: 1);
  final minSide = maxPhotoSide * short ~/ long;
  var sample = 1;
  while (short ~/ (sample * 2) >= minSide) {
    sample *= 2;
  }
  return (minSide: minSide, inSampleSize: sample);
}

/// Makes the cloud copy of a photo. The original is only read.
abstract interface class PhotoCompressor {
  Future<CompressedPhoto> compress(File original);
}

/// Uses `flutter_image_compress` on the phone.
class NativePhotoCompressor implements PhotoCompressor {
  const NativePhotoCompressor();

  @override
  Future<CompressedPhoto> compress(File original) async {
    final (width, height) = await _size(original) ?? (0, 0);
    var bytes = await _run(
      () => width == 0
          // Size unknown: a first pass to a size that is safe for memory.
          ? FlutterImageCompress.compressWithFile(
              original.path,
              minWidth: maxPhotoSide,
              minHeight: maxPhotoSide,
              quality: photoQuality,
            )
          : _compressFile(original, compressionTarget(width, height)),
    );
    var (w, h) = jpegSize(bytes);
    if (w > maxPhotoSide || h > maxPhotoSide) {
      // Only after a first pass of unknown size: shrink the result again.
      final target = compressionTarget(w, h);
      bytes = await _run(
        () => FlutterImageCompress.compressWithList(
          bytes,
          minWidth: target.minSide,
          minHeight: target.minSide,
          quality: photoQuality,
          keepExif: false,
        ),
      );
    }
    return CompressedPhoto.fromJpeg(bytes);
  }

  static Future<Uint8List?> _compressFile(
    File original,
    ({int minSide, int inSampleSize}) target,
  ) => FlutterImageCompress.compressWithFile(
    original.path,
    minWidth: target.minSide,
    minHeight: target.minSide,
    inSampleSize: target.inSampleSize,
    quality: photoQuality,
    // No location or camera data in the cloud copy; the original keeps it.
    keepExif: false,
    autoCorrectionAngle: true,
    format: CompressFormat.jpeg,
  );

  static Future<Uint8List> _run(Future<Uint8List?> Function() call) async {
    final bytes = await call();
    if (bytes == null || bytes.isEmpty) {
      throw const DamagedPhoto('the photo could not be compressed');
    }
    return bytes;
  }

  /// Width and height from the file's header, without decoding it.
  static Future<(int, int)?> _size(File file) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        final size = (descriptor.width, descriptor.height);
        descriptor.dispose();
        return size;
      } finally {
        buffer.dispose();
      }
    } on Object {
      return null; // A format the engine cannot read: the plugin may.
    }
  }
}
