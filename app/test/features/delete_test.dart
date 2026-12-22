import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/pump_app.dart';

void main() {
  /// An app with one item named "Spare keys" in "Drawer".
  Future<TestApp> appWithItem() async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    final places = PlaceRepository(app.database, now: app.clock.call);
    final id = await items.record(const PickedPhoto('/a.jpg'));
    await items.rename(id, 'Spare keys');
    await items.move(id, (await places.findOrCreate('Drawer')).id);
    return app;
  }

  Future<Item> onlyRow(TestApp app) =>
      app.database.select(app.database.items).getSingle();

  Future<void> deleteFromItemScreen(WidgetTester tester) async {
    await tester.tap(find.text('Spare keys'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
  }

  testWidgets('US4-1: delete removes the item at once, with no question, '
      'and offers undo', (tester) async {
    final app = await pumpApp(tester, app: await appWithItem());

    await deleteFromItemScreen(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.widgetWithText(ListTile, 'Spare keys'), findsNothing);
    expect(find.text('Item deleted'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect((await onlyRow(app)).deletedAt, isNotNull);
  });

  testWidgets('US4-2: undo within 5 seconds brings the item back', (
    tester,
  ) async {
    final app = await pumpApp(tester, app: await appWithItem());
    await deleteFromItemScreen(tester);

    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(ListTile, 'Spare keys');
    expect(tile, findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text('Drawer')),
      findsOneWidget,
    );
    expect(app.photos.saved, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
    expect((await onlyRow(app)).photoFile, isNotNull, reason: 'not removed');
  });

  testWidgets('US4-3: after the undo time the item and photo are gone', (
    tester,
  ) async {
    final app = await pumpApp(tester, app: await appWithItem());
    await deleteFromItemScreen(tester);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(find.text('Item deleted'), findsNothing);
    expect(app.photos.saved, isEmpty);
    final row = await onlyRow(app);
    expect(row.photoFile, isNull);
    expect(row.name, isNull);
    expect(find.text('Nothing recorded yet'), findsOneWidget);
  });
}
