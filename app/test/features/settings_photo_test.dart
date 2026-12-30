import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';

import '../support/pump_app.dart';

/// The photo backup section of Settings (specs/005-photo-sync, User
/// Stories 1 and 4).
void main() {
  Future<TestApp> openSettings(
    WidgetTester tester, {
    bool connected = true,
    bool photoBackup = false,
    int photos = 2,
  }) async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    for (var i = 0; i < photos; i++) {
      await items.record(PickedPhoto('/p$i.jpg'));
    }
    final settings = LocalSettingsStore(app.database);
    await settings.setOfferDismissed();
    if (connected) {
      app.account.signedIn = true;
      await settings.setAccount('owner@example.com');
    }
    if (photoBackup) {
      await SharedSettingsStore(
        app.database,
        StampClock(app.clock.call),
      ).setPhotoBackup(true);
    }
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    return app;
  }

  Future<bool> photoBackupOn(TestApp app) => SharedSettingsStore(
    app.database,
    StampClock(app.clock.call),
  ).photoBackup();

  Finder photoSwitch() => find.widgetWithText(SwitchListTile, 'Back up photos');

  testWidgets('US1-5: not connected, photo backup cannot be switched on', (
    tester,
  ) async {
    await openSettings(tester, connected: false);
    expect(find.text('Photo backup'), findsOneWidget);
    expect(
      find.textContaining('Connect Google Drive first to back up'),
      findsOneWidget,
    );
    expect(photoSwitch(), findsNothing);
  });

  testWidgets('US1-2, SC-009: 2 taps, after a confirmation that says it all', (
    tester,
  ) async {
    final app = await openSettings(tester);
    await tester.ensureVisible(photoSwitch());
    await tester.tap(photoSwitch());
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.textContaining('About 1 MB'), findsOneWidget); // 2 × 350 KB
    expect(find.textContaining('compressed'), findsOneWidget);
    expect(
      find.textContaining(RegExp('every phone', caseSensitive: false)),
      findsOneWidget,
    );
    expect(find.textContaining('Wi-Fi'), findsWidgets);
    expect(app.account.cloud.photoWrites, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Back up photos'));
    await tester.pumpAndSettle();
    expect(await photoBackupOn(app), isTrue);
    expect(tester.widget<SwitchListTile>(photoSwitch()).value, isTrue);
  });

  testWidgets('cancelling leaves photo backup off and sends nothing', (
    tester,
  ) async {
    final app = await openSettings(tester);
    await tester.ensureVisible(photoSwitch());
    await tester.tap(photoSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await photoBackupOn(app), isFalse);
    expect(app.account.cloud.photoWrites, isEmpty);
  });

  testWidgets('US4-1: progress, space used and Wi-Fi only', (tester) async {
    final app = await openSettings(tester, photoBackup: true);
    // Opening Settings runs a pass: both photos are sent.
    await tester.pumpAndSettle();
    expect(app.account.cloud.photoWrites, hasLength(2));
    expect(find.textContaining('All photos backed up'), findsOneWidget);
    expect(find.textContaining('in Google Drive'), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Wi-Fi only'), findsOneWidget);
  });

  testWidgets('US1-4, US4-2: photos wait for Wi-Fi, unless Wi-Fi only is off', (
    tester,
  ) async {
    final app = TestApp()..device.unmetered = false;
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    await items.record(const PickedPhoto('/p.jpg'));
    final settings = LocalSettingsStore(app.database);
    await settings.setOfferDismissed();
    app.account.signedIn = true;
    await settings.setAccount('owner@example.com');
    await SharedSettingsStore(
      app.database,
      StampClock(app.clock.call),
    ).setPhotoBackup(true);
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Waiting for Wi-Fi'), findsOneWidget);
    expect(app.account.cloud.photoWrites, isEmpty);

    final wifi = find.widgetWithText(SwitchListTile, 'Wi-Fi only');
    await tester.ensureVisible(wifi);
    await tester.tap(wifi);
    await tester.pumpAndSettle();
    expect(await settings.photoWifiOnly(), isFalse);
    expect(app.account.cloud.photoWrites, hasLength(1));
  });

  testWidgets('US4-3: switching off says what happens, then nothing moves', (
    tester,
  ) async {
    final app = await openSettings(tester, photoBackup: true);
    await tester.pumpAndSettle();
    final sent = app.account.cloud.photoWrites.length;
    await tester.ensureVisible(photoSwitch());
    await tester.tap(photoSwitch());
    await tester.pumpAndSettle();
    expect(
      find.textContaining(RegExp('every phone', caseSensitive: false)),
      findsOneWidget,
    );
    expect(find.textContaining('kept'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Stop'));
    await tester.pumpAndSettle();
    expect(await photoBackupOn(app), isFalse);

    // A new item is not sent.
    await ItemRepository(
      app.database,
      app.photos,
      now: app.clock.call,
    ).record(const PickedPhoto('/new.jpg'));
    // The list may have scrolled it out of view.
    await tester.scrollUntilVisible(find.text('Back up now'), -300);
    await tester.tap(find.text('Back up now'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(app.account.cloud.photoWrites, hasLength(sent));
    // US4-5: switching on again sends only the new one.
    await tester.ensureVisible(photoSwitch());
    await tester.tap(photoSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Back up photos'));
    await tester.pumpAndSettle();
    expect(app.account.cloud.photoWrites, hasLength(sent + 1));
  });

  group('the choice reaches Drive at once, not after the quiet time', () {
    Future<String?> photoBackupInDrive(TestApp app) async {
      final (_, blob) = app.account.cloud.writes.last;
      return Snapshot.fromJson(Codec.decode(blob.bytes))
          .settings[SharedSettingsStore.photoBackupKey]
          ?.value;
    }

    testWidgets('switching off', (tester) async {
      final app = await openSettings(tester, photoBackup: true);
      await tester.pumpAndSettle();
      await tester.ensureVisible(photoSwitch());
      await tester.tap(photoSwitch());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Stop'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(await photoBackupInDrive(app), 'off');
    });

    testWidgets('switching on', (tester) async {
      final app = await openSettings(tester);
      await tester.ensureVisible(photoSwitch());
      await tester.tap(photoSwitch());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Back up photos'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(await photoBackupInDrive(app), 'on');
    });
  });
}
