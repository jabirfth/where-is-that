import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/photo_codec.dart';

/// A cloud folder in memory. Records every write and can be told to fail.
class FakeStore implements CloudStore {
  final files = <String, Uint8List>{};

  /// Every blob written, in order: proves that uploads went through the
  /// codec.
  final writes = <(String, CompressedBlob)>[];

  /// Calls made, such as `list`, `read:name`, `write:name`.
  final calls = <String>[];

  /// The next call of each kind fails with this, then the failure is
  /// cleared. Keys: `list`, `read`, `write`, `delete`, `listPhotos`,
  /// `readPhoto`, `writePhoto`, `deletePhoto`.
  final failNext = <String, CloudFailureKind>{};

  /// When set, the next write fails and leaves the stored file as it was,
  /// as Drive does when an upload is cut.
  bool cutNextWrite = false;

  /// Files returned with damaged bytes, while kept intact in [files].
  final damaged = <String>{};

  void _maybeFail(String kind) {
    final failure = failNext.remove(kind);
    if (failure != null) throw CloudFailure(failure, 'scripted');
  }

  @override
  Future<List<CloudFile>> list() async {
    calls.add('list');
    _maybeFail('list');
    return [
      for (final MapEntry(:key, :value) in files.entries)
        CloudFile(
          name: key,
          checksum: md5.convert(value).toString(),
          size: value.length,
        ),
      if (unfilteredListing)
        for (final MapEntry(:key, :value) in photos.entries)
          CloudFile(
            name: 'photo-$key.jpg',
            checksum: md5.convert(value.bytes).toString(),
            size: value.bytes.length,
          ),
    ];
  }

  @override
  Future<Uint8List> read(String name) async {
    calls.add('read:$name');
    _maybeFail('read');
    final bytes = files[name];
    if (bytes == null) throw CloudFailure(CloudFailureKind.unknown, 'no $name');
    if (damaged.contains(name)) {
      return Uint8List.fromList([...bytes.take(bytes.length ~/ 2), 1, 2, 3]);
    }
    return bytes;
  }

  @override
  Future<void> write(String name, CompressedBlob blob) async {
    calls.add('write:$name');
    _maybeFail('write');
    if (cutNextWrite) {
      cutNextWrite = false;
      throw const CloudFailure(CloudFailureKind.offline, 'cut');
    }
    files[name] = blob.bytes;
    writes.add((name, blob));
  }

  @override
  Future<void> delete(String name) async {
    calls.add('delete:$name');
    _maybeFail('delete');
    files.remove(name);
  }

  int get storeCalls => calls.length;

  /// Photos by photo ID.
  final photos = <String, StoredPhoto>{};

  /// Every photo written, in order: proves that uploads went through the
  /// compressor.
  final photoWrites = <(String, CompressedPhoto)>[];

  /// The time given to new photos; tests move it to age them.
  DateTime now = DateTime.utc(2026, 12, 26, 12);

  /// When set, the next photo upload fails and stores nothing, as Drive
  /// does when an upload is cut.
  bool cutNextPhotoWrite = false;

  /// Photos returned with damaged bytes, as in a failed download; the
  /// listed MD5 still matches the stored bytes.
  final damagedPhotoReads = <String>{};

  /// Space left for photos; a write that does not fit fails with
  /// driveFull.
  int? photoSpaceLeft;

  /// As an increment 3 phone sees the folder: the state listing also shows
  /// the photo files.
  bool unfilteredListing = false;

  /// Replaces a stored photo's bytes, keeping its hash: a damaged copy in
  /// the cloud.
  void corruptPhoto(String photoId) {
    final photo = photos[photoId]!;
    photos[photoId] = StoredPhoto(
      Uint8List.fromList([...photo.bytes.take(photo.bytes.length ~/ 2)]),
      photo.sha256,
      photo.createdAt,
    );
  }

  @override
  Future<List<CloudPhoto>> listPhotos() async {
    calls.add('listPhotos');
    _maybeFail('listPhotos');
    return [
      for (final MapEntry(:key, :value) in photos.entries)
        CloudPhoto(
          photoId: key,
          size: value.bytes.length,
          md5: md5.convert(value.bytes).toString(),
          sha256: value.sha256,
          createdAt: value.createdAt,
        ),
    ];
  }

  /// While set, photo downloads wait for it.
  Completer<void>? holdPhotoReads;

  @override
  Future<Uint8List> readPhoto(String photoId) async {
    calls.add('readPhoto:$photoId');
    await holdPhotoReads?.future;
    _maybeFail('readPhoto');
    final photo = photos[photoId];
    if (photo == null) {
      throw CloudFailure(CloudFailureKind.unknown, 'no photo $photoId');
    }
    if (damagedPhotoReads.contains(photoId)) {
      return Uint8List.fromList([...photo.bytes.take(10), 0, 0]);
    }
    return photo.bytes;
  }

  /// While set, photo uploads wait for it: a slow connection.
  Completer<void>? holdPhotoWrites;

  @override
  Future<void> writePhoto(String photoId, CompressedPhoto photo) async {
    calls.add('writePhoto:$photoId');
    await holdPhotoWrites?.future;
    _maybeFail('writePhoto');
    if (cutNextPhotoWrite) {
      cutNextPhotoWrite = false;
      throw const CloudFailure(CloudFailureKind.offline, 'cut');
    }
    final left = photoSpaceLeft;
    if (left != null) {
      if (photo.bytes.length > left) {
        throw const CloudFailure(CloudFailureKind.driveFull, 'full');
      }
      photoSpaceLeft = left - photo.bytes.length;
    }
    photos[photoId] = StoredPhoto(photo.bytes, photo.sha256, now);
    photoWrites.add((photoId, photo));
  }

  @override
  Future<void> deletePhoto(String photoId) async {
    calls.add('deletePhoto:$photoId');
    _maybeFail('deletePhoto');
    photos.remove(photoId);
  }
}

class StoredPhoto {
  const StoredPhoto(this.bytes, this.sha256, this.createdAt);

  final Uint8List bytes;
  final String? sha256;
  final DateTime createdAt;
}
