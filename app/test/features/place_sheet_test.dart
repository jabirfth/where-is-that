import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';

import '../support/pump_app.dart';

void main() {
  Future<void> addPlace(TestApp app, String name, int lastUsedAt) => app
      .database
      .into(app.database.places)
      .insert(
        Place(
          id: name,
          name: name,
          nameKey: name.toLowerCase(),
          lastUsedAt: lastUsedAt,
          updatedAt: lastUsedAt,
        ),
      );

  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(BottomSheet), matching: finder);

  Finder placeField() => inSheet(find.byType(TextField));

  Future<Item> onlyItem(TestApp app) =>
      app.database.select(app.database.items).getSingle();

  /// Records an item with the fake camera and stays on its screen.
  Future<void> recordItem(WidgetTester tester) async {
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
  }

  Future<void> openPlaceSheet(WidgetTester tester) async {
    await tester.tap(find.text('Place'));
    await tester.pumpAndSettle();
  }

  testWidgets('US2-1: the sheet lists places, latest used first, with a '
      'field and no keyboard', (tester) async {
    final app = TestApp();
    await addPlace(app, 'Cellar', 1);
    await addPlace(app, 'Garage', 3);
    await addPlace(app, 'Attic', 2);
    await pumpApp(tester, app: app);
    await recordItem(tester);

    await openPlaceSheet(tester);

    expect(find.text('Choose a place'), findsOneWidget);
    expect(placeField(), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    final tops = [
      for (final name in ['Garage', 'Attic', 'Cellar'])
        tester.getTopLeft(inSheet(find.text(name))).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
  });

  testWidgets('US2-2: typing a new place and confirming creates it', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    await openPlaceSheet(tester);

    await tester.enterText(placeField(), 'Attic box 3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create "Attic box 3"'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Attic box 3'), findsOneWidget);
    final places = await app.database.select(app.database.places).get();
    expect(places.single.name, 'Attic box 3');
    expect((await onlyItem(app)).placeId, places.single.id);
  });

  testWidgets('US2-2: the keyboard Done key also creates the place', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    await openPlaceSheet(tester);

    await tester.enterText(placeField(), 'Shed');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect((await onlyItem(app)).placeId, isNotNull);
    expect(find.text('Shed'), findsOneWidget);
  });

  testWidgets('US2-3: a name differing only by case offers the existing '
      'place instead of creating one', (tester) async {
    final app = TestApp();
    await addPlace(app, 'Attic box 3', 1);
    await addPlace(app, 'Cellar', 2);
    await pumpApp(tester, app: app);
    await recordItem(tester);
    await openPlaceSheet(tester);

    await tester.enterText(placeField(), 'attic BOX 3');
    await tester.pumpAndSettle();

    expect(find.textContaining('Create'), findsNothing);
    expect(inSheet(find.text('Attic box 3')), findsOneWidget);
    expect(inSheet(find.text('Cellar')), findsNothing, reason: 'filtered');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await onlyItem(app)).placeId, 'Attic box 3');
    expect(await app.database.select(app.database.places).get(), hasLength(2));
  });

  testWidgets('US2-4: moving an item takes 3 taps from home', (tester) async {
    final app = TestApp();
    await addPlace(app, 'Garage', 1);
    await addPlace(app, 'Cellar', 2);
    await pumpApp(tester, app: app);
    await recordItem(tester); // goes to Cellar, the latest used
    await tester.pageBack();
    await tester.pumpAndSettle();

    var taps = 0;
    await tester.tap(find.text('Unnamed item'));
    taps++;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cellar'));
    taps++;
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text('Garage')));
    taps++;
    await tester.pumpAndSettle();

    expect(taps, lessThanOrEqualTo(3));
    expect((await onlyItem(app)).placeId, 'Garage');
    expect(find.text('Garage'), findsOneWidget);
  });

  testWidgets('a created place is used for the next item', (tester) async {
    final app = await pumpApp(tester);
    await recordItem(tester);
    await openPlaceSheet(tester);
    await tester.enterText(placeField(), 'Attic box 3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await recordItem(tester);

    expect(find.text('Attic box 3'), findsOneWidget);
    final items = await app.database.select(app.database.items).get();
    expect(items.map((i) => i.placeId).toSet(), hasLength(1));
  });
}
