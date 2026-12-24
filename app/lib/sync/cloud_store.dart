import 'dart:typed_data';

import 'codec.dart';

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
