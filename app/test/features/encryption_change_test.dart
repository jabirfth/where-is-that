import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/crypto/key_envelope.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/features/settings/settings_screen.dart';
import 'package:whereisthat/sync/codec.dart';

import '../support/crypto.dart';
import '../support/pump_app.dart';

/// User Story 4 in Settings: change the passphrase, get a new code.
void main() {
  const first = 'the passphrase of A';

  /// Settings open on a phone that switched encryption on.
  Future<TestApp> encryptedSettings(WidgetTester tester) async {
    final app = TestApp();
    final settings = LocalSettingsStore(app.database);
    await settings.setOfferDismissed();
    app.account.signedIn = true;
    await settings.setAccount('owner@example.com');
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final encryption = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    ).read(encryptionProvider);
    // No real sync after each change: it would outlive the test.
    encryption.onChanged = null;
    final pending = await tester.runAsync(() => encryption.prepare(first));
    await tester.runAsync(() => encryption.commit(pending!));
    await tester.pumpAndSettle();
    return app;
  }

  KeyEnvelope envelope(TestApp app) {
    final name = app.account.cloud.files.keys.singleWhere(
      (n) => n.startsWith('keys-'),
    );
    return KeyEnvelope.fromJson(
      Codec.decode(app.account.cloud.files[name]!),
      revision: KeyEnvelope.parseFileName(name)!.$2,
    );
  }

  Future<void> open(WidgetTester tester, String entry) async {
    await tester.scrollUntilVisible(
      find.text(entry),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.widgetWithText(TextField, field), text);
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
  }

  testWidgets('US4-1: the current secret, then the new passphrase twice', (
    tester,
  ) async {
    final app = await encryptedSettings(tester);
    expect(
      find.textContaining('switch encryption off and on again'),
      findsOneWidget,
    );
    await open(tester, 'Change passphrase');
    expect(find.text('Current passphrase'), findsOneWidget);

    await submit(tester, 'Passphrase or recovery code', 'not the passphrase');
    for (final label in ['Passphrase', 'Passphrase again']) {
      await tester.enterText(
        find.widgetWithText(TextField, label),
        'a second passphrase',
      );
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
    expect(
      find.text('This passphrase or code does not open your backup.'),
      findsOneWidget,
    );

    await submit(tester, 'Passphrase or recovery code', first);
    expect(find.text('New passphrase'), findsOneWidget);
    for (final label in ['Passphrase', 'Passphrase again']) {
      await tester.enterText(
        find.widgetWithText(TextField, label),
        'a second passphrase',
      );
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Passphrase changed.'), findsOneWidget);
    final key = await tester.runAsync(
      () =>
          envelope(app)
              .unlock(Passphrase('a second passphrase'), const FastKdf()),
    );
    expect(key, isNotNull);
  });

  testWidgets('US4-2: the passphrase, then the new code shown once', (
    tester,
  ) async {
    final app = await encryptedSettings(tester);
    await open(tester, 'New recovery code');
    await submit(tester, 'Passphrase', 'not the passphrase');
    expect(
      find.text('This passphrase or code does not open your backup.'),
      findsOneWidget,
    );
    await submit(tester, 'Passphrase', first);
    expect(find.text('Your recovery code'), findsOneWidget);
    final code = tester
        .widget<SelectableText>(find.byKey(const Key('recoveryCode')))
        .data!;
    FilledButton done() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'));
    expect(done().onPressed, isNull);
    await tester.tap(find.text('I have saved it'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    final key = await tester.runAsync(
      () => envelope(app).unlock(RecoveryCode.parse(code), const FastKdf()),
    );
    expect(key, isNotNull);
  });
}
