import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart'
    show AccessDeniedException;
import 'package:http/http.dart' as http;

import 'cloud_store.dart';
import 'codec.dart';

/// The hidden app folder of the owner's Google Drive (`appDataFolder`,
/// scope `drive.appdata`): the app sees no other file.
class DriveStore implements CloudStore {
  /// [onDenied] runs when Google refuses the access token, for example
  /// after the owner removed the app's access in their Google account.
  DriveStore(http.Client client, {this._onDenied})
    : _api = drive.DriveApi(client);

  final Future<void> Function()? _onDenied;

  static const _folder = 'appDataFolder';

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
        pageSize: 100,
        pageToken: pageToken,
        $fields: 'nextPageToken, files(id, name, md5Checksum, size)',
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
  Future<void> write(String name, CompressedBlob blob) => _guard(() async {
    final media = drive.Media(
      Stream.value(blob.bytes),
      blob.bytes.length,
      contentType: 'application/gzip',
    );
    final id = await _idOf(name);
    if (id == null) {
      final created = await _api.files.create(
        drive.File(name: name, parents: [_folder]),
        uploadMedia: media,
        $fields: 'id',
      );
      if (created.id case final newId?) _ids[name] = newId;
    } else {
      // Drive keeps the previous content until the upload completes.
      await _api.files.update(
        drive.File(),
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
