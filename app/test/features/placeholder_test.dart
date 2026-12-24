import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/features/item/item_photo.dart';

import '../support/pump_app.dart';

/// Items recorded on another phone have no photo here (FR-005).
void main() {
  /// "Ladder", from another phone, in "Garage"; plus "Attic".
  Future<TestApp> appWithRemoteItem() async {
    final app = TestApp();
    final places = PlaceRepository(app.database, now: app.clock.call);
    final garage = await places.findOrCreate('Garage');
    await places.findOrCreate('Attic');
    await app.database
        .into(app.database.items)
        .insert(
          ItemsCompanion.insert(
            id: 'remote',
            name: const Value('Ladder'),
            nameKey: const Value('ladder'),
            placeId: Value(garage.id),
            photoId: const Value('elsewhere'),
            createdAt: 1,
            updatedAt: 1 << 45,
            nameAt: 1,
            placeAt: 1,
            deletedChangedAt: 1,
          ),
        );
    await LocalSettingsStore(app.database).setOfferDismissed();
    return app;
  }

  Finder placeholders() => find.byWidgetPredicate(
    (w) => w is ItemPhoto && w.file == null,
  );

  Future<Item> row(TestApp app) => (app.database.select(
    app.database.items,
  )..where((t) => t.id.equals('remote'))).getSingle();

  testWidgets('shows a placeholder in the recent items, search results, a '
      "place's contents and the item screen", (tester) async {
    await pumpApp(tester, app: await appWithRemoteItem());
    expect(placeholders(), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lad');
    await tester.pumpAndSettle();
    expect(placeholders(), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Places'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Garage'));
    await tester.pumpAndSettle();
    expect(placeholders(), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ladder'));
    await tester.pumpAndSettle();
    expect(placeholders(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the screen reader still names the item', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, app: await appWithRemoteItem());
    await tester.tap(find.text('Ladder'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('No photo of Ladder on this phone'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('it can be renamed, moved, deleted and brought back', (
    tester,
  ) async {
    final app = await pumpApp(tester, app: await appWithRemoteItem());
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);

    await tester.tap(find.text('Ladder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Step');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect((await row(app)).name, 'Step');

    await tester.tap(find.text('Garage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attic').last);
    await tester.pumpAndSettle();
    expect(find.text('Attic'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect((await row(app)).deletedAt, isNotNull);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await row(app)).deletedAt, isNull);

    await items.delete('remote');
    await items.undoDelete('remote');
    expect((await row(app)).deletedAt, isNull);
  });
}
