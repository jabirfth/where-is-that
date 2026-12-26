import 'dart:typed_data';

import 'codec.dart';
import 'photo_codec.dart';

/// The only door to the cloud. Nothing else knows which cloud is used
/// (constitution, technical constraints).
abstract interface class CloudStore {
  /// Every file of the app's folder.
  Future<List<CloudFile>> list();

  /// The bytes of [name] as stored, still compressed.
  Future<Uint8List> read(String name);

  /// Creates or replaces [name]. Only compressed data can be written.
  Future<void> write(String name, CompressedBlob blob);

  Future<void> delete(String name);

  /// Every photo in the cloud (specs/005-photo-sync/data-model.md).
  Future<List<CloudPhoto>> listPhotos();

  Future<Uint8List> readPhoto(String photoId);

  /// Creates the photo. Only a [CompressedPhoto] can be sent (FR-004).
  Future<void> writePhoto(String photoId, CompressedPhoto photo);

  Future<void> deletePhoto(String photoId);
}

/// A photo in the cloud, as listed.
class CloudPhoto {
  const CloudPhoto({
    required this.photoId,
    required this.size,
    required this.md5,
    required this.sha256,
    required this.createdAt,
  });

  final String photoId;
  final int size;

  /// Checksum computed by the cloud: a download that does not match it
  /// failed in transit.
  final String md5;

  /// Hash stored by the phone that sent it; null when missing, which makes
  /// the copy unusable.
  final String? sha256;
  final DateTime createdAt;

  @override
  String toString() => 'CloudPhoto($photoId, $size)';
}

class CloudFile {
  const CloudFile({
    required this.name,
    required this.checksum,
    required this.size,
  });

  final String name;

  /// Changes whenever the content changes (Drive's md5Checksum).
  final String checksum;
  final int size;

  @override
  String toString() => 'CloudFile($name, $checksum, $size)';
}

enum CloudFailureKind { offline, signInNeeded, driveFull, unknown }

/// The only error a [CloudStore] reports.
class CloudFailure implements Exception {
  const CloudFailure(this.kind, [this.cause]);

  final CloudFailureKind kind;
  final Object? cause;

  @override
  String toString() => 'CloudFailure(${kind.name}, $cause)';
}
