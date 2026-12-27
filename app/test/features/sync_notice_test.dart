import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';

import '../support/pump_app.dart';

/// User Story 5, scenario 6: a small notice when sync needs the owner.
void main() {
  Future<TestApp> appWith(SyncProblem? problem) async {
    final app = TestApp();
    final settings = LocalSettingsStore(app.database);
    await ItemRepository(
      app.database,
      app.photos,
      now: app.clock.call,
    ).record(const PickedPhoto('/a.jpg'));
    await settings.setAccount('owner@example.com');
    app.account.signedIn = true;
    if (problem != null) await settings.setProblem(problem);
    return app;
  }

  final shown = {
    SyncProblem.signInNeeded: 'sign in again',
    SyncProblem.driveFull: 'Google Drive is full',
    SyncProblem.newerVersion: 'newer version',
  };
  for (final MapEntry(key: problem, value: text) in shown.entries) {
    testWidgets('${problem.name}: a notice that opens Settings', (
      tester,
    ) async {
      await pumpApp(tester, app: await appWith(problem));
      expect(find.textContaining(text), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Add'), findsOneWidget);
      await tester.tap(find.textContaining(text));
      await tester.pumpAndSettle();
      expect(find.text('Cloud backup'), findsOneWidget);
    });
  }

  for (final problem in [
    null,
    SyncProblem.offline,
    SyncProblem.damagedFile,
    SyncProblem.unknown,
  ]) {
    testWidgets('${problem?.name ?? 'no problem'}: no notice', (tester) async {
      await pumpApp(tester, app: await appWith(problem));
      expect(find.byIcon(Icons.cloud_off), findsNothing);
    });
  }

  // specs/005-photo-sync, User Story 6: photo problems that need the owner.
  for (final MapEntry(key: problem, value: text) in {
    PhotoProblem.driveFull: 'Google Drive is full',
    PhotoProblem.signInNeeded: 'sign in again',
  }.entries) {
    testWidgets('photo ${problem.name}: a notice that opens Settings', (
      tester,
    ) async {
      final app = await appWith(null);
      await LocalSettingsStore(app.database).setPhotoProblem(problem);
      await pumpApp(tester, app: app);
      expect(find.textContaining(text), findsOneWidget);
      await tester.tap(find.textContaining(text));
      await tester.pumpAndSettle();
      expect(find.text('Cloud backup'), findsOneWidget);
    });
  }

  for (final problem in [
    PhotoProblem.waitingForWifi,
    PhotoProblem.offline,
    PhotoProblem.phoneFull,
  ]) {
    testWidgets('photo ${problem.name}: no notice', (tester) async {
      final app = await appWith(null);
      await LocalSettingsStore(app.database).setPhotoProblem(problem);
      await pumpApp(tester, app: app);
      expect(find.byIcon(Icons.cloud_off), findsNothing);
    });
  }
}
