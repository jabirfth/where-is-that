import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart'
    show AccessDeniedException;
import 'package:http/http.dart' as http;

import '../crypto/data_key.dart';
import 'cloud_store.dart';
import 'codec.dart';
import 'photo_codec.dart';

/// The hidden app folder of the owner's Google Drive (`appDataFolder`,
/// scope `drive.appdata`): the app sees no other file.
class DriveStore implements CloudStore {
  /// [onDenied] runs when Google refuses the access token, for example
  /// after the owner removed the app's access in their Google account.
  DriveStore(http.Client client, {this._onDenied})
    : _api = drive.DriveApi(client);

  final Future<void> Function()? _onDenied;

  static const _folder = 'appDataFolder';
  static const _statePrefix = 'state-';
  static const _keysPrefix = 'keys-';
  static const _offPrefix = 'off-';

  /// The Drive property naming the key of a sealed file.
  static const _keyProperty = 'k';
  static const _photoPrefix = 'photo-';
  static const _photoSuffix = '.jpg';

  /// Version of the photo files, stored with each one.
  static const _photoFormat = '1';

  /// Photo file ids by photo id, from the last photo listing.
  final _photoIds = <String, String>{};

  /// True once the photos were listed: an id missing then is a new photo.
  bool _photosListed = false;

  final drive.DriveApi _api;

  /// File ids by name, from the last listing.
  final _ids = <String, String>{};

  @override
  Future<List<CloudFile>> list() => _guard(() async {
    final files = <CloudFile>[];
    String? pageToken;
    _ids.clear();
    do {
      final page = await _api.files.list(
        spaces: _folder,
        q:
            "name contains '$_statePrefix' or name contains '$_keysPrefix' "
            "or name contains '$_offPrefix'",
        pageSize: 100,
        pageToken: pageToken,
        $fields:
            'nextPageToken, files(id, name, md5Checksum, size, appProperties)',
      );
      for (final file in page.files ?? const <drive.File>[]) {
        final name = file.name;
        final id = file.id;
        if (name == null || id == null) continue;
        _ids[name] = id;
        files.add(
          CloudFile(
            name: name,
            checksum: file.md5Checksum ?? '',
            size: int.tryParse(file.size ?? '') ?? 0,
            keyId: _keyIdOf(file.appProperties),
          ),
        );
      }
      pageToken = page.nextPageToken;
    } while (pageToken != null);
    return files;
  });

  @override
  Future<Uint8List> read(String name) => _guard(() async {
    final id = await _idOf(name);
    if (id == null) throw CloudFailure(CloudFailureKind.unknown, 'no $name');
    final media = await _api.files.get(
      id,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  });

  @override
  Future<void> write(String name, CloudBlob blob) => _guard(() async {
    final media = drive.Media(
      Stream.value(blob.bytes),
      blob.bytes.length,
      contentType: 'application/gzip',
    );
    final id = await _idOf(name);
    if (id == null) {
      final created = await _api.files.create(
        drive.File(
          name: name,
          parents: [_folder],
          appProperties: {
            if (blob.keyId case final keyId?) _keyProperty: keyId.text,
          },
        ),
        uploadMedia: media,
        $fields: 'id',
      );
      if (created.id case final newId?) _ids[name] = newId;
    } else {
      // Drive keeps the previous content until the upload completes.
      await _api.files.update(
        // A null value removes the property: a plain file has no k.
        drive.File(appProperties: {_keyProperty: blob.keyId?.text}),
        id,
        uploadMedia: media,
        $fields: 'id',
      );
    }
  });

  @override
  Future<void> delete(String name) => _guard(() async {
    final id = await _idOf(name);
    if (id == null) return;
    await _api.files.delete(id);
    _ids.remove(name);
  });

  @override
  Future<List<CloudPhoto>> listPhotos() => _guard(() async {
    final photos = <CloudPhoto>[];
    String? pageToken;
    _photoIds.clear();
    _photosListed = false;
    do {
      final page = await _api.files.list(
        spaces: _folder,
        q: "name contains '$_photoPrefix'",
        pageSize: 1000,
        pageToken: pageToken,
        $fields:
            'nextPageToken, '
            'files(id, name, md5Checksum, size, createdTime, appProperties)',
      );
      for (final file in page.files ?? const <drive.File>[]) {
        final name = file.name;
        final id = file.id;
        if (name == null ||
            id == null ||
            !name.startsWith(_photoPrefix) ||
            !name.endsWith(_photoSuffix)) {
          continue;
        }
        final photoId = name.substring(
          _photoPrefix.length,
          name.length - _photoSuffix.length,
        );
        _photoIds[photoId] = id;
        photos.add(
          CloudPhoto(
            photoId: photoId,
            size: int.tryParse(file.size ?? '') ?? 0,
            md5: file.md5Checksum ?? '',
            sha256: file.appProperties?['sha256'],
            createdAt: (file.createdTime ?? DateTime.now()).toUtc(),
            keyId: _keyIdOf(file.appProperties),
          ),
        );
      }
      pageToken = page.nextPageToken;
    } while (pageToken != null);
    _photosListed = true;
    return photos;
  });

  @override
  Future<Uint8List> readPhoto(String photoId) => _guard(() async {
    final id = await _photoIdOf(photoId);
    if (id == null) {
      throw CloudFailure(CloudFailureKind.unknown, 'no photo $photoId');
    }
    final media = await _api.files.get(
      id,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  });

  @override
  Future<void> writePhoto(String photoId, CloudPhotoBlob photo) =>
      _guard(() async {
        // One multipart upload: Drive stores the content only once all of
        // it has arrived, so a cut upload leaves nothing new (FR-008) and
        // a cut replacement leaves the previous copy.
        final media = drive.Media(
          Stream.value(photo.bytes),
          photo.bytes.length,
          contentType: 'image/jpeg',
        );
        if (!_photosListed && !_photoIds.containsKey(photoId)) {
          await listPhotos();
        }
        final existing = _photoIds[photoId];
        if (existing != null) {
          // In place: the file keeps its createdTime, which the 24-hour
          // clean-up rule reads. Null values remove a property.
          await _api.files.update(
            drive.File(
              appProperties: {
                _keyProperty: photo.keyId?.text,
                'sha256': photo.sha256,
                'v': _photoFormat,
              },
            ),
            existing,
            uploadMedia: media,
            $fields: 'id',
          );
          return;
        }
        final created = await _api.files.create(
          drive.File(
            name: '$_photoPrefix$photoId$_photoSuffix',
            parents: [_folder],
            appProperties: {
              if (photo.keyId case final keyId?) _keyProperty: keyId.text,
              'sha256': ?photo.sha256,
              'v': _photoFormat,
            },
          ),
          uploadMedia: media,
          $fields: 'id',
        );
        if (created.id case final newId?) _photoIds[photoId] = newId;
      });

  static KeyId? _keyIdOf(Map<String, String?>? properties) {
    final text = properties?[_keyProperty];
    if (text == null) return null;
    try {
      return KeyId.fromText(text);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> deletePhoto(String photoId) => _guard(() async {
    final id = await _photoIdOf(photoId);
    if (id == null) return;
    await _api.files.delete(id);
    _photoIds.remove(photoId);
  });

  Future<String?> _photoIdOf(String photoId) async {
    if (!_photoIds.containsKey(photoId)) await listPhotos();
    return _photoIds[photoId];
  }

  Future<String?> _idOf(String name) async {
    if (!_ids.containsKey(name)) await list();
    return _ids[name];
  }

  /// Reports every error as a [CloudFailure]. When Google refuses the
  /// access, the refused token is dropped first.
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await _classify(call);
    } on CloudFailure catch (failure) {
      if (failure.kind == CloudFailureKind.signInNeeded) {
        await _onDenied?.call();
      }
      rethrow;
    }
  }

  static Future<T> _classify<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on CloudFailure {
      rethrow;
    } on AccessDeniedException catch (error) {
      // Google's 401 with a WWW-Authenticate header, turned into this by
      // the signed-in client: the access was removed or has expired.
      throw CloudFailure(CloudFailureKind.signInNeeded, error);
    } on drive.DetailedApiRequestError catch (error) {
      final reasons = [for (final e in error.errors) e.reason];
      final kind = switch (error.status) {
        401 => CloudFailureKind.signInNeeded,
        403 when reasons.contains('storageQuotaExceeded') =>
          CloudFailureKind.driveFull,
        403 => CloudFailureKind.signInNeeded,
        _ => CloudFailureKind.unknown,
      };
      throw CloudFailure(kind, error);
    } on SocketException catch (error) {
      throw CloudFailure(CloudFailureKind.offline, error);
    } on http.ClientException catch (error) {
      throw CloudFailure(CloudFailureKind.offline, error);
    } on TimeoutException catch (error) {
      throw CloudFailure(CloudFailureKind.offline, error);
    } on Object catch (error) {
      throw CloudFailure(CloudFailureKind.unknown, error);
    }
  }
}
