import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;

import 'account.dart';
import 'cloud_store.dart';
import 'drive_store.dart';
import 'google_config.dart';

/// Google sign-in on Android, limited to the Drive app folder.
/// See specs/004-cloud-sync/research.md, "Sign-in and Drive access".
///
/// Checked by hand (quickstart step 1): the Google calls cannot run in
/// unit tests.
class GoogleAccount implements Account {
  static const _scopes = [drive.DriveApi.driveAppdataScope];

  Future<void>? _initialized;
  GoogleSignInAccount? _user;

  Future<void> _ready() => _initialized ??= GoogleSignIn.instance.initialize(
    serverClientId: googleServerClientId,
  );

  @override
  bool get supported => true;

  @override
  Future<String?> restore() async {
    await _ready();
    _user = await GoogleSignIn.instance.attemptLightweightAuthentication();
    return _user?.email;
  }

  @override
  Future<String?> connect() async {
    await _ready();
    try {
      final user = await GoogleSignIn.instance.authenticate(scopeHint: _scopes);
      await user.authorizationClient.authorizeScopes(_scopes);
      _user = user;
      return user.email;
    } on GoogleSignInException {
      // Cancelled, refused or unavailable: nothing is sent.
      return null;
    }
  }

  @override
  Future<CloudStore?> store() async {
    await _ready();
    final client =
        _user?.authorizationClient ?? GoogleSignIn.instance.authorizationClient;
    final GoogleSignInClientAuthorization? authorization;
    try {
      authorization = await client.authorizationForScopes(_scopes);
    } on GoogleSignInException catch (error) {
      throw CloudFailure(CloudFailureKind.unknown, error);
    }
    if (authorization == null) return null;
    return DriveStore(authorization.authClient(scopes: _scopes));
  }

  @override
  Future<void> signOut() async {
    await _ready();
    // Never disconnect(): it revokes the grant, and the cloud copy is kept.
    await GoogleSignIn.instance.signOut();
    _user = null;
  }
}
