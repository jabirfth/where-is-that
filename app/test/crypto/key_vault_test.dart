import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('write then read gives the same ring; clear removes it', () async {
    final vault = SecureKeyVault();
    final key = DataKey.generate();
    await vault.write('owner@example.com', KeyRing.empty.add(key));
    final ring = await vault.read('owner@example.com');
    expect(ring.current?.id, key.id);
    expect(ring.current?.bytes, key.bytes);

    await vault.clear('owner@example.com');
    expect((await vault.read('owner@example.com')).keys, isEmpty);
  });

  test('two accounts never share a ring', () async {
    final vault = SecureKeyVault();
    await vault.write('a@example.com', KeyRing.empty.add(DataKey.generate()));
    expect((await vault.read('b@example.com')).keys, isEmpty);
  });

  test('the entry is keyed by a hash of the account, not the address', () {
    final name = SecureKeyVault.entryName('Owner@Example.com');
    expect(name, startsWith('keyRing:'));
    expect(name, isNot(contains('example')));
    expect(name, SecureKeyVault.entryName('owner@example.com'));
  });

  test(
    'an unreadable entry reads as an empty ring and is not deleted',
    () async {
      final name = SecureKeyVault.entryName('owner@example.com');
      FlutterSecureStorage.setMockInitialValues({name: 'not json'});
      final vault = SecureKeyVault();
      expect((await vault.read('owner@example.com')).keys, isEmpty);
      expect(await const FlutterSecureStorage().read(key: name), 'not json');
    },
  );

  test('a read failure reads as an empty ring', () async {
    final vault = SecureKeyVault(storage: _FailingStorage());
    expect((await vault.read('owner@example.com')).keys, isEmpty);
  });
}

class _FailingStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => throw PlatformException(code: 'keystore');
}
