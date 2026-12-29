import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/features/settings/settings_screen.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/crypto.dart';
import '../support/pump_app.dart';

/// User Story 1 in Settings: switching encryption on.
void main() {
  Future<TestApp> openSettings(
    WidgetTester tester, {
    bool connected = true,
    bool supported = true,
  }) async {
    final app = TestApp();
    app.account.supported = supported;
    final settings = LocalSettingsStore(app.database);
    await settings.setOfferDismissed();
    if (connected) {
      app.account.signedIn = true;
      await settings.setAccount('owner@example.com');
    }
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    return app;
  }

  Encryption encryptionOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SettingsScreen)))
          .read(encryptionProvider);

  Finder encryptionSwitch() =>
      find.widgetWithText(SwitchListTile, 'Encrypt the cloud copy');

  Future<void> tapSwitch(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      encryptionSwitch(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(encryptionSwitch());
    await tester.pumpAndSettle();
  }

  Future<void> typePassphrase(
    WidgetTester tester,
    String first, [
    String? second,
  ]) async {
    await tester.enterText(find.widgetWithText(TextField, 'Passphrase'), first);
    await tester.enterText(
      find.widgetWithText(TextField, 'Passphrase again'),
      second ?? first,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
  }

  bool cloudTouched(TestApp app) =>
      app.account.cloud.files.keys.any((n) => n.startsWith('keys-'));

  testWidgets('US1-1: without cloud backup, encryption cannot be switched on', (
    tester,
  ) async {
    await openSettings(tester, connected: false);
    await tester.scrollUntilVisible(
      find.text('Encryption'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Connect Google Drive first to encrypt'),
      findsOneWidget,
    );
    final tile = tester.widget<SwitchListTile>(encryptionSwitch());
    expect(tile.onChanged, isNull);
  });

  testWidgets('where cloud backup is not offered, there is no encryption '
      'section', (tester) async {
    await openSettings(tester, connected: false, supported: false);
    expect(find.text('Encryption'), findsNothing);
    expect(encryptionSwitch(), findsNothing);
  });

  testWidgets('US1-2: the passphrase is asked twice; a weak or mismatched '
      'one is refused with the reason', (tester) async {
    final app = await openSettings(tester);
    await tapSwitch(tester);
    expect(find.text('Choose a passphrase'), findsOneWidget);

    await typePassphrase(tester, 'too short');
    expect(find.text('Use at least 12 characters.'), findsOneWidget);
    expect(find.text('Your recovery code'), findsNothing);

    await typePassphrase(tester, 'a long enough phrase', 'another long phrase');
    expect(find.text('The two passphrases differ.'), findsOneWidget);
    expect(find.text('Your recovery code'), findsNothing);
    expect(cloudTouched(app), isFalse);
  });

  testWidgets('FR-017: the typed passphrase can be shown on demand', (
    tester,
  ) async {
    await openSettings(tester);
    await tapSwitch(tester);
    TextField field() =>
        tester.widget<TextField>(find.widgetWithText(TextField, 'Passphrase'));
    expect(field().obscureText, isTrue);
    await tester.tap(find.byTooltip('Show passphrase').first);
    await tester.pump();
    expect(field().obscureText, isFalse);
    await tester.tap(find.byTooltip('Hide passphrase').first);
    await tester.pump();
    expect(field().obscureText, isTrue);
  });

  testWidgets('US1-3, FR-016: the code is shown with the warning and Share; '
      'Turn on waits for the tick', (tester) async {
    final app = await openSettings(tester);
    await tapSwitch(tester);
    await typePassphrase(tester, 'a long enough phrase');
    expect(find.text('Your recovery code'), findsOneWidget);

    final code = find.byKey(const Key('recoveryCode'));
    final text = tester.widget<SelectableText>(code).data!;
    expect(text, matches(RegExp(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{2}$')));
    expect(find.textContaining('passphrase or this code'), findsOneWidget);
    expect(find.textContaining('cannot be recovered'), findsOneWidget);
    expect(find.textContaining('not shown again'), findsOneWidget);
    expect(find.textContaining('this phone are not affected'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Share'));
    await tester.pumpAndSettle();
    expect(app.shared, [text]);

    FilledButton turnOn() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Turn on'),
    );
    expect(turnOn().onPressed, isNull);
    expect(cloudTouched(app), isFalse);

    await tester.tap(find.text('I have saved it'));
    await tester.pump();
    expect(turnOn().onPressed, isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(cloudTouched(app), isTrue);
    expect((await app.vault.read('owner@example.com')).current, isNotNull);
    expect(tester.widget<SwitchListTile>(encryptionSwitch()).value, isTrue);
  });

  testWidgets('US1-6: leaving at any step keeps encryption off and the cloud '
      'untouched', (tester) async {
    final app = await openSettings(tester);

    await tapSwitch(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tapSwitch(tester);
    await typePassphrase(tester, 'a long enough phrase');
    await tester.tap(find.text('I have saved it'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(cloudTouched(app), isFalse);
    expect(app.vault.writes, isEmpty);
    expect(tester.widget<SwitchListTile>(encryptionSwitch()).value, isFalse);
  });

  testWidgets('FR-012: Settings shows the files left and the photos waiting '
      'for Wi-Fi', (tester) async {
    final app = await openSettings(tester);
    final encryption = encryptionOf(tester);
    // No real sync after commit: it would outlive the test.
    encryption.onChanged = null;
    final pending = await tester.runAsync(
      () => encryption.prepare('a long enough phrase'),
    );
    await tester.runAsync(() => encryption.commit(pending!));
    await tester.runAsync(
      () async =>
          encryption.resolve(app.account.cloud, await app.account.cloud.list()),
    );
    await tester.runAsync(() => encryption.reportStateLeft(2));
    await tester.runAsync(
      () => encryption.reportPhotosLeft(3, waitingForWifi: true),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      encryptionSwitch(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('This phone holds the key'), findsOneWidget);
    expect(find.textContaining('Encrypting: 5 files left'), findsOneWidget);
    expect(find.textContaining('Some photos wait for Wi-Fi'), findsOneWidget);
    expect(KeyRing.empty.keys, isEmpty);
  });

  testWidgets('a phone that has not synced yet never makes a second key '
      'for an encrypted account', (tester) async {
    final app = await openSettings(tester);
    final (envelope, _, _) = (await tester.runAsync(
      () => KeyEnvelope.create(
        Passphrase('the phrase of another phone'),
        stamp: 1,
        kdf: const FastKdf(),
      ),
    ))!;
    await tester.runAsync(
      () => app.account.cloud.write(
        envelope.fileName,
        CloudBlob.plain(Codec.encode(envelope.toJson())),
      ),
    );
    await tapSwitch(tester);
    expect(find.text('Choose a passphrase'), findsNothing);
    expect(
      find.textContaining('Your passphrase is needed on this phone'),
      findsOneWidget,
    );
    expect(
      app.account.cloud.files.keys.where((n) => n.startsWith('keys-')),
      hasLength(1),
    );
  });
}
