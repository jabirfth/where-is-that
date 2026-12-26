import 'package:whereisthat/sync/account.dart';
import 'package:whereisthat/sync/cloud_store.dart';

import 'fake_store.dart';

enum ConnectAnswer { accept, cancel, refuse }

/// An account that answers as the test says, over a [FakeStore].
class FakeAccount implements Account {
  FakeAccount({FakeStore? store, this.email = 'owner@example.com'})
    : cloud = store ?? FakeStore();

  final FakeStore cloud;
  String email;
  ConnectAnswer answer = ConnectAnswer.accept;

  /// When true, the silent access fails: the owner must sign in again.
  bool expired = false;
  bool signedIn = false;
  int connectCalls = 0;
  int signOutCalls = 0;

  @override
  bool supported = true;

  @override
  Future<String?> restore() async => signedIn && !expired ? email : null;

  @override
  Future<String?> connect() async {
    connectCalls++;
    if (answer != ConnectAnswer.accept) return null;
    signedIn = true;
    expired = false;
    return email;
  }

  @override
  Future<CloudStore?> store() async => signedIn && !expired ? cloud : null;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    signedIn = false;
  }
}
