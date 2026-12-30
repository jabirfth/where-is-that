import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/drive_store.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/jpeg.dart';

void main() {
  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  http.Response error(int status, String reason) => json({
    'error': {
      'code': status,
      'message': reason,
      'errors': [
        {'reason': reason, 'message': reason},
      ],
    },
  }, status);

  test('list pages through the app folder only', () async {
    final requests = <http.Request>[];
    final store = DriveStore(
      MockClient((request) async {
        requests.add(request);
        final page = request.url.queryParameters['pageToken'];
        return json({
          if (page == null) 'nextPageToken': 'two',
          'files': [
            {
              'id': page == null ? 'id1' : 'id2',
              'name': page == null ? 'state-a.json.gz' : 'state-b.json.gz',
              'md5Checksum': page == null ? 'm1' : 'm2',
              'size': '10',
            },
          ],
        });
      }),
    );
    final files = await store.list();
    expect(files.map((f) => f.name), ['state-a.json.gz', 'state-b.json.gz']);
    expect(files.first.checksum, 'm1');
    expect(files.first.size, 10);
    expect(requests, hasLength(2));
    for (final r in requests) {
      expect(r.method, 'GET');
      expect(r.url.path, '/drive/v3/files');
      expect(r.url.queryParameters['spaces'], 'appDataFolder');
      // Photos are listed apart, so a sync of items does not page
      // through them (specs/005-photo-sync/research.md).
      expect(
        r.url.queryParameters['q'],
        "name contains 'state-' or name contains 'keys-' "
        "or name contains 'off-'",
      );
    }
    expect(requests.last.url.queryParameters['pageToken'], 'two');
  });

  test('write creates a new file in the app folder with gzip bytes', () async {
    final requests = <http.Request>[];
    final store = DriveStore(
      MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') return json({'files': <Object>[]});
        return json({'id': 'new', 'name': 'state-a.json.gz'});
      }),
    );
    final blob = Codec.encode({'a': 1});
    await store.write('state-a.json.gz', CloudBlob.plain(blob));
    final upload = requests.last;
    expect(upload.method, 'POST');
    expect(upload.url.path, '/upload/drive/v3/files');
    expect(upload.body, contains('"appDataFolder"'));
    expect(upload.body, contains('"state-a.json.gz"'));
    expect(upload.body, contains('application/gzip'));
    expect(upload.body, contains(base64.encode(blob.bytes)));
  });

  test('write replaces an existing file in place', () async {
    final requests = <http.Request>[];
    final store = DriveStore(
      MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return json({
            'files': [
              {'id': 'id1', 'name': 'state-a.json.gz', 'md5Checksum': 'm'},
            ],
          });
        }
        return json({'id': 'id1'});
      }),
    );
    await store.write(
      'state-a.json.gz',
      CloudBlob.plain(Codec.encode({'a': 2})),
    );
    final upload = requests.last;
    expect(upload.method, 'PATCH');
    expect(upload.url.path, '/upload/drive/v3/files/id1');
    expect(upload.body, isNot(contains('"appDataFolder"')));
  });

  test('read downloads the media of the named file', () async {
    final bytes = Codec.encode({'a': 3}).bytes;
    final requests = <http.Request>[];
    final store = DriveStore(
      MockClient((request) async {
        requests.add(request);
        if (request.url.queryParameters['alt'] == 'media') {
          return http.Response.bytes(
            bytes,
            200,
            headers: {'content-type': 'application/gzip'},
          );
        }
        return json({
          'files': [
            {'id': 'id9', 'name': 'state-b.json.gz', 'md5Checksum': 'm'},
          ],
        });
      }),
    );
    expect(await store.read('state-b.json.gz'), bytes);
    expect(requests.last.url.path, '/drive/v3/files/id9');
  });

  group('photos', () {
    test('listPhotos pages through photo files, with their hash', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          final page = request.url.queryParameters['pageToken'];
          return json({
            if (page == null) 'nextPageToken': 'two',
            'files': [
              {
                'id': page == null ? 'f1' : 'f2',
                'name': page == null ? 'photo-p1.jpg' : 'photo-p2.jpg',
                'md5Checksum': 'm',
                'size': '300000',
                'createdTime': '2026-12-26T10:00:00.000Z',
                'appProperties': {
                  'sha256': page == null ? 'h1' : 'h2',
                  'v': '1',
                },
              },
            ],
          });
        }),
      );
      final photos = await store.listPhotos();
      expect(photos.map((p) => p.photoId), ['p1', 'p2']);
      expect(photos.first.size, 300000);
      expect(photos.first.md5, 'm');
      expect(photos.first.sha256, 'h1');
      expect(photos.first.createdAt, DateTime.utc(2026, 12, 26, 10));
      for (final r in requests) {
        expect(r.url.queryParameters['spaces'], 'appDataFolder');
        expect(r.url.queryParameters['q'], "name contains 'photo-'");
        expect(r.url.queryParameters['pageSize'], '1000');
        expect(r.url.queryParameters['fields'], contains('appProperties'));
        expect(r.url.queryParameters['fields'], contains('createdTime'));
      }
    });

    test('a photo without its hash is listed with none', () async {
      final store = DriveStore(
        MockClient(
          (_) async => json({
            'files': [
              {
                'id': 'f1',
                'name': 'photo-p1.jpg',
                'md5Checksum': 'm',
                'size': '1',
                'createdTime': '2026-12-26T10:00:00.000Z',
              },
            ],
          }),
        ),
      );
      expect((await store.listPhotos()).single.sha256, isNull);
    });

    test('writePhoto creates a JPEG in the app folder with its hash', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          return json({'id': 'new'});
        }),
      );
      final photo = CompressedPhoto.fromJpeg(fakeJpeg(1600, 1200));
      await store.writePhoto('p1', CloudPhotoBlob.plain(photo));
      final upload = requests.last;
      expect(upload.method, 'POST');
      expect(upload.url.path, '/upload/drive/v3/files');
      expect(upload.body, contains('"photo-p1.jpg"'));
      expect(upload.body, contains('"appDataFolder"'));
      expect(upload.body, contains('"sha256":"${photo.sha256}"'));
      expect(upload.body, contains('"v":"1"'));
      expect(upload.body, contains('image/jpeg'));
      expect(upload.body, contains(base64.encode(photo.bytes)));
    });

    test('readPhoto and deletePhoto find the file by its photo id', () async {
      final bytes = fakeJpeg(10, 10);
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          if (request.url.queryParameters['alt'] == 'media') {
            return http.Response.bytes(
              bytes,
              200,
              headers: {'content-type': 'image/jpeg'},
            );
          }
          if (request.method == 'DELETE') return http.Response('', 204);
          return json({
            'files': [
              {
                'id': 'f7',
                'name': 'photo-p7.jpg',
                'md5Checksum': 'm',
                'size': '1',
                'createdTime': '2026-12-26T10:00:00.000Z',
              },
            ],
          });
        }),
      );
      expect(await store.readPhoto('p7'), bytes);
      expect(requests.last.url.path, '/drive/v3/files/f7');
      await store.deletePhoto('p7');
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.path, '/drive/v3/files/f7');
    });

    test('a full Drive refuses a photo with driveFull', () async {
      final store = DriveStore(
        MockClient((_) async => error(403, 'storageQuotaExceeded')),
      );
      await expectLater(
        store.writePhoto(
          'p1',
          CloudPhotoBlob.plain(CompressedPhoto.fromJpeg(fakeJpeg(8, 8))),
        ),
        throwsA(
          isA<CloudFailure>().having(
            (f) => f.kind,
            'kind',
            CloudFailureKind.driveFull,
          ),
        ),
      );
    });
  });

  group('encryption (specs/006-cloud-encryption)', () {
    final key = DataKey.generate();

    Map<String, Object?> metadataOf(http.Request upload) {
      // The first part of the multipart upload is the file's metadata.
      final body = upload.body;
      final start = body.indexOf('{');
      final end = body.indexOf('\r\n', start);
      return jsonDecode(body.substring(start, end)) as Map<String, Object?>;
    }

    test('a sealed write carries k and no sha256', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') return json({'files': <Object>[]});
          return json({'id': 'new'});
        }),
      );
      final blob = CloudBlob.sealed(
        Codec.encode({'a': 1}),
        key,
        'state-a.json.gz',
      );
      await store.write('state-a.json.gz', blob);
      final meta = metadataOf(requests.last);
      expect(meta['appProperties'], {'k': key.id.text});
      expect(requests.last.body, contains(base64.encode(blob.bytes)));
    });

    test('a plain write over a sealed file clears k', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') {
            return json({
              'files': [
                {
                  'id': 'id1',
                  'name': 'state-a.json.gz',
                  'md5Checksum': 'm',
                  'appProperties': {'k': key.id.text},
                },
              ],
            });
          }
          return json({'id': 'id1'});
        }),
      );
      await store.write(
        'state-a.json.gz',
        CloudBlob.plain(Codec.encode({'a': 1})),
      );
      final upload = requests.last;
      expect(upload.method, 'PATCH');
      expect(metadataOf(upload)['appProperties'], {'k': null});
    });

    test('list reads k, and lists envelopes and markers', () async {
      final store = DriveStore(
        MockClient(
          (_) async => json({
            'files': [
              {
                'id': 'a',
                'name': 'state-a.json.gz',
                'md5Checksum': 'm',
                'appProperties': {'k': key.id.text},
              },
              {
                'id': 'b',
                'name': 'keys-${key.id.text}-5.json.gz',
                'md5Checksum': 'm',
              },
              {'id': 'c', 'name': 'off-${key.id.text}.bin', 'md5Checksum': 'm'},
              {
                'id': 'd',
                'name': 'state-b.json.gz',
                'md5Checksum': 'm',
                'appProperties': {'k': 'not a key id'},
              },
            ],
          }),
        ),
      );
      final files = await store.list();
      expect(files.map((f) => f.name), [
        'state-a.json.gz',
        'keys-${key.id.text}-5.json.gz',
        'off-${key.id.text}.bin',
        'state-b.json.gz',
      ]);
      expect(files[0].keyId, key.id);
      expect(files[1].keyId, isNull);
      expect(files[3].keyId, isNull, reason: 'an unreadable k is ignored');
    });

    test('listPhotos reads k', () async {
      final store = DriveStore(
        MockClient(
          (_) async => json({
            'files': [
              {
                'id': 'f1',
                'name': 'photo-p1.jpg',
                'md5Checksum': 'm',
                'size': '1',
                'createdTime': '2026-12-26T10:00:00.000Z',
                'appProperties': {'k': key.id.text, 'v': '1'},
              },
            ],
          }),
        ),
      );
      final photo = (await store.listPhotos()).single;
      expect(photo.keyId, key.id);
      expect(photo.sha256, isNull);
    });

    test('a sealed photo carries k and no sha256', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') return json({'files': <Object>[]});
          return json({'id': 'new'});
        }),
      );
      final photo = CompressedPhoto.fromJpeg(fakeJpeg(16, 16));
      await store.writePhoto('p1', CloudPhotoBlob.sealed(photo, key, 'p1'));
      final upload = requests.last;
      expect(upload.method, 'POST');
      expect(metadataOf(upload)['appProperties'], {'k': key.id.text, 'v': '1'});
    });

    test('writePhoto on an existing photo replaces it in place', () async {
      final requests = <http.Request>[];
      final store = DriveStore(
        MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') {
            return json({
              'files': [
                {
                  'id': 'f1',
                  'name': 'photo-p1.jpg',
                  'md5Checksum': 'm',
                  'size': '1',
                  'createdTime': '2026-12-26T10:00:00.000Z',
                  'appProperties': {'sha256': 'h', 'v': '1'},
                },
              ],
            });
          }
          return json({'id': 'f1'});
        }),
      );
      await store.listPhotos();
      final photo = CompressedPhoto.fromJpeg(fakeJpeg(16, 16));
      await store.writePhoto('p1', CloudPhotoBlob.sealed(photo, key, 'p1'));
      final upload = requests.last;
      expect(upload.method, 'PATCH');
      expect(upload.url.path, '/upload/drive/v3/files/f1');
      expect(metadataOf(upload)['appProperties'], {
        'k': key.id.text,
        'sha256': null,
        'v': '1',
      });
      expect(metadataOf(upload), isNot(contains('parents')));
    });

    test(
      'a new photo does not list the folder again for each upload',
      () async {
        final requests = <http.Request>[];
        final store = DriveStore(
          MockClient((request) async {
            requests.add(request);
            if (request.method == 'GET') return json({'files': <Object>[]});
            return json({'id': 'new-${requests.length}'});
          }),
        );
        await store.listPhotos();
        final photo = CompressedPhoto.fromJpeg(fakeJpeg(16, 16));
        await store.writePhoto('p1', CloudPhotoBlob.plain(photo));
        await store.writePhoto('p2', CloudPhotoBlob.plain(photo));
        expect(requests.where((r) => r.method == 'GET'), hasLength(1));
      },
    );
  });

  group('errors become CloudFailure', () {
    Future<CloudFailureKind> kindOf(MockClientHandler handler) async {
      try {
        await DriveStore(MockClient(handler)).list();
      } on CloudFailure catch (failure) {
        return failure.kind;
      }
      fail('no failure');
    }

    test('no network', () async {
      expect(
        await kindOf((_) async => throw const SocketException('down')),
        CloudFailureKind.offline,
      );
      expect(
        await kindOf((_) async => throw http.ClientException('reset')),
        CloudFailureKind.offline,
      );
    });

    test('access expired or removed', () async {
      expect(
        await kindOf((_) async => error(401, 'authError')),
        CloudFailureKind.signInNeeded,
      );
      expect(
        await kindOf((_) async => error(403, 'insufficientPermissions')),
        CloudFailureKind.signInNeeded,
      );
    });

    // Google answers a removed or revoked access with 401 and a
    // WWW-Authenticate header, which the signed-in client turns into an
    // AccessDeniedException before the Drive API sees the reply.
    test('access removed in the Google account', () async {
      var denied = 0;
      final signedIn = auth.authenticatedClient(
        MockClient(
          (_) async => http.Response(
            '{"error": {"code": 401, "message": "Invalid Credentials"}}',
            401,
            headers: {
              'content-type': 'application/json',
              'www-authenticate':
                  'Bearer realm="https://accounts.google.com/", '
                  'error="invalid_token"',
            },
          ),
        ),
        auth.AccessCredentials(
          auth.AccessToken(
            'Bearer',
            'revoked',
            DateTime.now().toUtc().add(const Duration(hours: 1)),
          ),
          null,
          const ['https://www.googleapis.com/auth/drive.appdata'],
        ),
      );
      final store = DriveStore(signedIn, onDenied: () async => denied++);
      await expectLater(
        store.list(),
        throwsA(
          isA<CloudFailure>().having(
            (f) => f.kind,
            'kind',
            CloudFailureKind.signInNeeded,
          ),
        ),
      );
      // The refused token is dropped, so that signing in gets a new one.
      expect(denied, 1);
    });

    test('Drive full', () async {
      expect(
        await kindOf((_) async => error(403, 'storageQuotaExceeded')),
        CloudFailureKind.driveFull,
      );
    });

    test('anything else', () async {
      expect(
        await kindOf((_) async => error(500, 'backendError')),
        CloudFailureKind.unknown,
      );
      expect(
        await kindOf((_) async => http.Response('not json', 200)),
        CloudFailureKind.unknown,
      );
    });
  });
}
