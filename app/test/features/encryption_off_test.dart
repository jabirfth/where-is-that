import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/features/settings/settings_screen.dart';
import 'package:whereisthat/sync/encryption.dart';

import '../support/pump_app.dart';

/// User Story 5 in Settings: the switch-off confirmation.
void main() {
  const first = 'the passphrase of A';

  Finder encryptionSwitch() =>
      find.widgetWithText(SwitchListTile, 'Encrypt the cloud copy');

  Future<(TestApp, Encryption)> encryptedSettings(WidgetTester tester) async {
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
    await tester.scrollUntilVisible(
      encryptionSwitch(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    return (app, encryption);
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Passphrase or recovery code'),
      text,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Switch off'));
    await tester.pumpAndSettle();
  }

  testWidgets('US5-1: the confirmation states the consequence for every '
      'phone, then asks for the passphrase', (tester) async {
    final (app, encryption) = await encryptedSettings(tester);
    expect(tester.widget<SwitchListTile>(encryptionSwitch()).value, isTrue);

    await tester.tap(encryptionSwitch());
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.textContaining('no longer be protected'), findsOneWidget);
    expect(find.textContaining('every phone'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      app.account.cloud.files.keys.where((n) => n.startsWith('off-')),
      isEmpty,
    );

    await tester.tap(encryptionSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Switch off'));
    await tester.pumpAndSettle();
    await submit(tester, 'not the passphrase');
    expect(
      find.text('This passphrase or code does not open your backup.'),
      findsOneWidget,
    );
    await submit(tester, first);

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      app.account.cloud.files.keys.where((n) => n.startsWith('off-')),
      hasLength(1),
    );
    expect(tester.widget<SwitchListTile>(encryptionSwitch()).value, isFalse);

    await tester.runAsync(() => encryption.reportStateLeft(2));
    await tester.pumpAndSettle();
    expect(find.textContaining('Decrypting: 2 files left'), findsOneWidget);
  });
}
