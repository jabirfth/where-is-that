import 'dart:typed_data';

import '../crypto/data_key.dart';
import 'codec.dart';
import 'photo_codec.dart';

/// The only door to the cloud. Nothing else knows which cloud is used
/// (constitution, technical constraints).
abstract interface class CloudStore {
  /// The state files, key envelopes (`keys-*`) and off markers (`off-*`)
  /// of the app's folder; photos are listed by [listPhotos].
  Future<List<CloudFile>> list();

  /// The bytes of [name] as stored, still compressed and maybe sealed.
  Future<Uint8List> read(String name);

  /// Creates or replaces [name]. Only compressed data, plain or sealed,
  /// can be written; a sealed file is marked with its key identity.
  Future<void> write(String name, CloudBlob blob);

  Future<void> delete(String name);

  /// Every photo in the cloud (specs/005-photo-sync/data-model.md).
  Future<List<CloudPhoto>> listPhotos();

  Future<Uint8List> readPhoto(String photoId);

  /// Creates the photo, or replaces it in place keeping its creation time.
  /// Only a compressed photo, plain or sealed, can be sent (FR-004).
  Future<void> writePhoto(String photoId, CloudPhotoBlob photo);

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
    this.keyId,
  });

  final String photoId;
  final int size;

  /// Checksum computed by the cloud: a download that does not match it
  /// failed in transit.
  final String md5;

  /// Hash stored by the phone that sent a plain copy; null when missing,
  /// which makes a plain copy unusable. A sealed copy has none.
  final String? sha256;
  final DateTime createdAt;

  /// The key a sealed copy names (Drive property `k`); null when plain.
  /// A hint for progress: the bytes decide.
  final KeyId? keyId;

  @override
  String toString() => 'CloudPhoto($photoId, $size, ${keyId?.text})';
}

class CloudFile {
  const CloudFile({
    required this.name,
    required this.checksum,
    required this.size,
    this.keyId,
  });

  final String name;

  /// Changes whenever the content changes (Drive's md5Checksum).
  final String checksum;
  final int size;

  /// The key a sealed file names (Drive property `k`); null when plain.
  final KeyId? keyId;

  @override
  String toString() => 'CloudFile($name, $checksum, $size, ${keyId?.text})';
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
