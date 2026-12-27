import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/app.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/providers.dart';

import '../support/fake_store.dart';
import '../support/jpeg.dart';
import '../support/pump_app.dart';

/// The home card offering the photos in Drive while photo backup is off
/// (specs/005-photo-sync, FR-022, User Story 3 scenarios 4 to 6).
void main() {
  /// A reinstalled app: 2 items whose photo is only in the cloud, photo
  /// backup off, connected.
  Future<TestApp> reinstalled(WidgetTester tester) async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    for (var i = 0; i < 2; i++) {
      final id = await items.record(PickedPhoto('/p$i.jpg'));
      final row = await (app.database.select(
        app.database.items,
      )..where((t) => t.id.equals(id))).getSingle();
      final bytes = fakeJpeg(1600, 1200, seed: i, bodyBytes: 600 * 1024);
      app.account.cloud.photos[row.photoId!] = StoredPhoto(
        bytes,
        sha256.convert(bytes).toString(),
        DateTime.utc(2026, 12, 20),
      );
      await (app.database.update(app.database.items)
            ..where((t) => t.id.equals(id)))
          .write(const ItemsCompanion(photoFile: Value(null)));
    }
    final settings = LocalSettingsStore(app.database);
    await settings.setOfferDismissed();
    app.account.signedIn = true;
    await settings.setAccount('owner@example.com');
    await pumpApp(tester, app: app);
    // A photo pass, as after the first sync.
    await ProviderScope.containerOf(tester.element(find.byType(WhereIsThatApp)))
        .read(photoSyncProvider)
        .run();
    await tester.pumpAndSettle();
    return app;
  }

  Finder card() => find.text('Photos in Google Drive');

  testWidgets('US3-4: the card states how many photos, their size, and that '
      'nothing is sent', (tester) async {
    await reinstalled(tester);
    expect(card(), findsOneWidget);
    expect(find.textContaining('2 photos'), findsOneWidget);
    expect(find.textContaining('about 2 MB'), findsOneWidget);
    expect(find.textContaining('nothing is sent'), findsOneWidget);
    expect(find.textContaining('Wi-Fi'), findsOneWidget);
  });

  testWidgets('US3-5: Download fetches the photos; photo backup stays off', (
    tester,
  ) async {
    final app = await reinstalled(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Download'));
    await tester.pumpAndSettle();
    expect(card(), findsNothing);
    final rows = await app.database.select(app.database.items).get();
    expect(rows.every((r) => r.photoFile != null), isTrue);
    expect(app.account.cloud.photoWrites, isEmpty);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final photoSwitch = find.widgetWithText(SwitchListTile, 'Back up photos');
    await tester.ensureVisible(photoSwitch);
    expect(tester.widget<SwitchListTile>(photoSwitch).value, isFalse);
  });

  testWidgets('US3-6: No, thanks hides the card for good', (tester) async {
    final app = await reinstalled(tester);
    await tester.tap(find.widgetWithText(TextButton, 'No, thanks'));
    await tester.pumpAndSettle();
    expect(card(), findsNothing);
    expect(
      await LocalSettingsStore(app.database).photoOffer(),
      PhotoOfferAnswer.declined,
    );
    final rows = await app.database.select(app.database.items).get();
    expect(rows.every((r) => r.photoFile == null), isTrue);
  });

  testWidgets('while downloading on mobile data, Settings shows the photos '
      'left, the wait for Wi-Fi and the Wi-Fi only switch', (tester) async {
    final app = await reinstalled(tester);
    app.device.unmetered = false;
    await tester.tap(find.widgetWithText(TextButton, 'Download'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Downloading the photos'), findsOneWidget);
    expect(find.textContaining('2 photos to download'), findsOneWidget);
    expect(find.textContaining('Waiting for Wi-Fi'), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Wi-Fi only'), findsOneWidget);
  });
}
