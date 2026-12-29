import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/features/encryption/unlock_screen.dart';
import 'package:whereisthat/features/settings/settings_screen.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/crypto.dart';
import '../support/pump_app.dart';

/// User Story 2 on screen: the notice, the unlock screen, and Settings on
/// a locked phone. User Story 3, scenario 1: a phone just connected.
void main() {
  const passphrase = 'the passphrase of A';

  /// A phone connected to an account that another phone encrypted. Returns
  /// the app and the recovery code.
  Future<(TestApp, String)> lockedApp({bool restored = true}) async {
    final app = TestApp();
    final settings = LocalSettingsStore(app.database);
    await ItemRepository(
      app.database,
      app.photos,
      now: app.clock.call,
    ).record(const PickedPhoto('/a.jpg'));
    await settings.setOfferDismissed();
    await settings.setAccount('owner@example.com');
    if (restored) await settings.setUploadedHash('plain:abc');
    app.account.signedIn = true;
    final (envelope, _, code) = await KeyEnvelope.create(
      Passphrase(passphrase),
      stamp: 1,
      kdf: const FastKdf(),
    );
    await app.account.cloud.write(
      envelope.fileName,
      CloudBlob.plain(Codec.encode(envelope.toJson())),
    );
    await settings.setProblem(SyncProblem.passphraseNeeded);
    return (app, code.text);
  }

  Encryption encryptionOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(encryptionProvider);

  Future<void> openUnlock(WidgetTester tester) async {
    await tester.tap(find.textContaining('Enter your passphrase'));
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);
  }

  Future<void> enter(WidgetTester tester, String text) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Passphrase or recovery code'),
      text,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
  }

  testWidgets('US2-1: the notice opens the unlock screen in one tap; the '
      'passphrase opens the backup', (tester) async {
    final (app, _) = await lockedApp();
    await pumpApp(tester, app: app);
    expect(
      find.textContaining('Enter your passphrase to keep syncing'),
      findsOneWidget,
    );
    await openUnlock(tester);

    await enter(tester, passphrase);
    expect(find.byType(UnlockScreen), findsNothing);
    expect((await app.vault.read('owner@example.com')).current, isNotNull);
    expect(encryptionOf(tester).mode, isA<SealedMode>());
  });

  testWidgets('US2-3: a wrong entry is refused, the code is accepted', (
    tester,
  ) async {
    final (app, code) = await lockedApp();
    await pumpApp(tester, app: app);
    await openUnlock(tester);

    await enter(tester, 'not the passphrase');
    expect(
      find.text('This passphrase or code does not open your backup.'),
      findsOneWidget,
    );
    expect(find.byType(UnlockScreen), findsOneWidget);
    expect(app.vault.writes, isEmpty);

    await enter(tester, code.toLowerCase().replaceAll('-', ' '));
    expect(find.byType(UnlockScreen), findsNothing);
    expect(app.vault.writes, isNotEmpty);
  });

  testWidgets('FR-017: the typed text can be shown', (tester) async {
    final (app, _) = await lockedApp();
    await pumpApp(tester, app: app);
    await openUnlock(tester);
    TextField field() => tester.widget<TextField>(
      find.widgetWithText(TextField, 'Passphrase or recovery code'),
    );
    expect(field().obscureText, isTrue);
    await tester.tap(find.byTooltip('Show passphrase'));
    await tester.pump();
    expect(field().obscureText, isFalse);
  });

  testWidgets('US2-1: Settings shows encryption on and the passphrase '
      'needed, with a way to enter it', (tester) async {
    final (app, _) = await lockedApp();
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final encryption = encryptionOf(tester);
    await tester.runAsync(
      () async =>
          encryption.resolve(app.account.cloud, await app.account.cloud.list()),
    );
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(SwitchListTile, 'Encrypt the cloud copy');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(
      find.textContaining('Your passphrase is needed on this phone'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Enter passphrase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter passphrase'));
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);
    await enter(tester, passphrase);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('US3-1: a phone just connected says the backup is encrypted', (
    tester,
  ) async {
    final (app, _) = await lockedApp(restored: false);
    await pumpApp(tester, app: app);
    expect(
      find.textContaining('Your backup is encrypted. Enter your passphrase'),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('Your backup is encrypted'));
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);
    expect(find.textContaining('Your backup is encrypted'), findsOneWidget);
  });

  testWidgets('US3-3, FR-009: I have neither warns, then starts a new copy '
      'with a new passphrase and code', (tester) async {
    final (app, _) = await lockedApp();
    await pumpApp(tester, app: app);
    await openUnlock(tester);
    final old = app.account.cloud.files.keys.single;

    await tester.tap(find.text('I have neither'));
    await tester.pumpAndSettle();
    expect(find.text('Start a new cloud copy?'), findsOneWidget);
    expect(find.textContaining('deletes it for good'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(UnlockScreen), findsOneWidget);

    await tester.tap(find.text('I have neither'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a passphrase'), findsOneWidget);
    expect(app.account.cloud.files.keys, [old], reason: 'nothing yet');

    for (final label in ['Passphrase', 'Passphrase again']) {
      await tester.enterText(
        find.widgetWithText(TextField, label),
        'a brand new passphrase',
      );
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
    expect(find.text('Your recovery code'), findsOneWidget);
    await tester.tap(find.text('I have saved it'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await tester.pumpAndSettle();

    expect(find.byType(UnlockScreen), findsNothing);
    expect(app.account.cloud.files.keys, isNot(contains(old)));
    expect(
      app.account.cloud.files.keys.where((n) => n.startsWith('keys-')),
      hasLength(1),
    );
    expect((await app.vault.read('owner@example.com')).current, isNotNull);
  });
}
