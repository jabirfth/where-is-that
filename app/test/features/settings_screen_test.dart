import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/local_settings.dart';

import '../support/pump_app.dart';

/// User Story 4 of specs/004-cloud-sync/spec.md.
void main() {
  Future<TestApp> openSettings(
    WidgetTester tester, {
    bool connected = false,
    SyncProblem? problem,
    bool supported = true,
  }) async {
    final app = TestApp();
    app.account.supported = supported;
    final settings = LocalSettingsStore(app.database);
    if (connected) {
      app.account.signedIn = true;
      await settings.setAccount('owner@example.com');
      await settings.setLastSyncAt(
        DateTime.utc(2026, 12, 20, 9, 30).millisecondsSinceEpoch,
      );
    }
    if (problem != null) await settings.setProblem(problem);
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    return app;
  }

  testWidgets('US4-1: not connected: state and Connect', (tester) async {
    await openSettings(tester);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Connect Google Drive'), findsOneWidget);
    expect(find.text('Back up now'), findsNothing);
  });

  testWidgets('US4-1: connected: account and last backup', (tester) async {
    await openSettings(tester, connected: true);
    expect(find.text('Connected as owner@example.com'), findsOneWidget);
    expect(find.textContaining('Last backup: '), findsOneWidget);
    expect(find.textContaining('Dec 20'), findsOneWidget);
  });

  testWidgets('US4-2: Back up now runs a sync and shows the new time', (
    tester,
  ) async {
    final app = await openSettings(tester, connected: true);
    final before = await LocalSettingsStore(app.database).lastSyncAt();
    await tester.tap(find.text('Back up now'));
    await tester.pumpAndSettle();
    expect(app.account.cloud.files, hasLength(1));
    final after = await LocalSettingsStore(app.database).lastSyncAt();
    expect(after, greaterThan(before!));
  });

  testWidgets('US4-3, US4-4: photos and the deleting action are explained', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.textContaining('Photos stay on this phone'), findsOneWidget);
    expect(
      find.textContaining('apps connected to your Google Drive'),
      findsOneWidget,
    );
    expect(find.textContaining('deletes the cloud copy'), findsOneWidget);
    expect(
      find.textContaining('can see only its own hidden folder'),
      findsOneWidget,
    );
  });

  testWidgets('US4-5: Disconnect states its consequence first; Cancel '
      'changes nothing', (tester) async {
    final app = await openSettings(tester, connected: true);
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect Google Drive?'), findsOneWidget);
    expect(
      find.textContaining('copy in your Google Drive is kept'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Connected as owner@example.com'), findsOneWidget);
    expect(app.account.signOutCalls, 0);
  });

  testWidgets('US4-5: confirming disconnects; nothing more is sent', (
    tester,
  ) async {
    final app = await openSettings(tester, connected: true);
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
    expect(app.account.signOutCalls, 1);
    expect(await LocalSettingsStore(app.database).account(), isNull);
  });

  final messages = {
    SyncProblem.offline: 'No connection',
    SyncProblem.signInNeeded: 'sign in again',
    SyncProblem.driveFull: 'Google Drive is full',
    SyncProblem.damagedFile: 'could not be read',
    SyncProblem.newerVersion: 'newer version',
    SyncProblem.unknown: 'did not complete',
  };
  for (final MapEntry(key: problem, value: text) in messages.entries) {
    testWidgets('shows the ${problem.name} problem in plain words', (
      tester,
    ) async {
      await openSettings(tester, connected: true, problem: problem);
      expect(find.textContaining(text), findsOneWidget);
      expect(
        find.text('Sign in'),
        problem == SyncProblem.signInNeeded ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('Sign in fixes an expired sign-in', (tester) async {
    final app = await openSettings(
      tester,
      connected: true,
      problem: SyncProblem.signInNeeded,
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(app.account.connectCalls, 1);
    expect(find.textContaining('sign in again'), findsNothing);
  });

  testWidgets('on iPhone, the section says backup comes later', (tester) async {
    await openSettings(tester, supported: false);
    expect(find.textContaining('comes in a later version'), findsOneWidget);
    expect(find.text('Connect Google Drive'), findsNothing);
  });
}
