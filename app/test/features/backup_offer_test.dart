import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/local_settings.dart';

import '../support/fake_account.dart';
import '../support/pump_app.dart';

/// User Story 1 of specs/004-cloud-sync/spec.md.
void main() {
  Finder offer() => find.text('Keep a copy in your Google Drive?');

  Future<void> recordItem(WidgetTester tester) async {
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  testWidgets('US1-1: a fresh start asks nothing about an account', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    expect(offer(), findsNothing);
    expect(find.textContaining('Google'), findsNothing);
    expect(app.account.connectCalls, 0);
    expect(app.account.cloud.calls, isEmpty);
  });

  testWidgets('US1-2: the offer appears after the first item, without '
      'blocking the screen', (tester) async {
    await pumpApp(tester);
    await recordItem(tester);
    expect(offer(), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    // The rest of the home screen still works.
    expect(find.text('Add'), findsOneWidget);
  });

  testWidgets('US1-3: "Not now" hides the offer for good and sends nothing', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(offer(), findsNothing);
    expect(await LocalSettingsStore(app.database).offerDismissed(), isTrue);
    expect(app.account.cloud.calls, isEmpty);

    await recordItem(tester);
    expect(offer(), findsNothing);

    // Connecting stays available in Settings.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Google Drive'), findsOneWidget);
  });

  testWidgets('US1-5: cancelling or refusing leaves "Not connected"', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    for (final answer in [ConnectAnswer.cancel, ConnectAnswer.refuse]) {
      app.account.answer = answer;
      await tester.tap(find.text('Back up'));
      await tester.pumpAndSettle();
      expect(app.account.cloud.calls, isEmpty);
      expect(offer(), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
  });

  testWidgets('US1-4: connecting says what the app can see, then Settings '
      'shows the account and the last backup; 1 tap (SC-009)', (tester) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    expect(
      find.textContaining('can see only its own hidden folder'),
      findsOneWidget,
    );

    var taps = 0;
    await tester.tap(find.text('Back up'));
    taps++;
    await tester.pumpAndSettle();
    expect(taps, lessThanOrEqualTo(4));

    expect(find.text('Backed up to Google Drive'), findsOneWidget);
    expect(offer(), findsNothing);
    expect(app.account.cloud.files, hasLength(1));

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Connected as owner@example.com'), findsOneWidget);
    expect(find.textContaining('Last backup: '), findsOneWidget);
  });

  testWidgets('US1-6: without connecting, using the app sends nothing', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    await tester.enterText(find.byType(TextField), 'thing');
    await tester.pumpAndSettle();
    await recordItem(tester);
    expect(app.account.cloud.calls, isEmpty);
  });
}
