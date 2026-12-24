import 'cloud_store.dart';

/// The owner's cloud account. Only this and [CloudStore] know which
/// cloud is used.
abstract interface class Account {
  /// False where cloud backup is not available yet (iPhone, until
  /// increment 7).
  bool get supported;

  /// Signs in again without any screen, when the phone was connected
  /// before. The account email, or null.
  Future<String?> restore();

  /// Asks the owner to choose an account and allow access, from a tap.
  /// The account email, or null when cancelled or refused.
  Future<String?> connect();

  /// The app's cloud folder, reached without any screen; null when the
  /// owner must sign in again.
  Future<CloudStore?> store();

  /// Forgets the sign-in on this phone. The cloud copy is kept.
  Future<void> signOut();
}

/// Cloud backup is not available on this platform yet.
class UnsupportedAccount implements Account {
  const UnsupportedAccount();

  @override
  bool get supported => false;

  @override
  Future<String?> restore() async => null;

  @override
  Future<String?> connect() async => null;

  @override
  Future<CloudStore?> store() async => null;

  @override
  Future<void> signOut() async {}
}
