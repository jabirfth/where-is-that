import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/drive_store.dart';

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
    await store.write('state-a.json.gz', blob);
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
    await store.write('state-a.json.gz', Codec.encode({'a': 2}));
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
