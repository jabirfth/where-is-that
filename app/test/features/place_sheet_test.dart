import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/search_key.dart';

import '../support/pump_app.dart';

void main() {
  Future<void> addPlace(
    TestApp app,
    String id,
    int lastUsedAt, {
    String? name,
    String? parent,
  }) => app.database
      .into(app.database.places)
      .insert(
        Place(
          id: id,
          name: name ?? id,
          nameKey: searchKey(name ?? id),
          parentId: parent,
          lastUsedAt: lastUsedAt,
          updatedAt: lastUsedAt,
          nameAt: lastUsedAt,
          parentAt: lastUsedAt,
          deletedChangedAt: lastUsedAt,
        ),
      );

  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(BottomSheet), matching: finder);

  Finder placeField() => inSheet(find.byType(TextField));

  /// The section of the sheet that lists every place, below the recent ones.
  Finder inAllPlaces(Finder finder) => find.descendant(
    of: find.byKey(const ValueKey('allPlaces')),
    matching: finder,
  );

  Finder inRecent(Finder finder) => find.descendant(
    of: find.byKey(const ValueKey('recentPlaces')),
    matching: finder,
  );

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

  Future<void> openInSheet(WidgetTester tester, String name) async {
    await tester.tap(inAllPlaces(find.byTooltip('Open $name')));
    await tester.pumpAndSettle();
  }

  group('choosing and creating', () {
    testWidgets('the sheet has a title and a field, and no keyboard', (
      tester,
    ) async {
      final app = TestApp();
      await addPlace(app, 'Cellar', 1);
      await pumpApp(tester, app: app);
      await recordItem(tester);

      await openPlaceSheet(tester);

      expect(find.text('Choose a place'), findsOneWidget);
      expect(placeField(), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('typing a new place and confirming creates it', (tester) async {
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
      expect(places.single.parentId, isNull);
      expect((await onlyItem(app)).placeId, places.single.id);
    });

    testWidgets('the keyboard Done key also creates the place', (tester) async {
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

    testWidgets('a name differing only by case offers the existing place '
        'instead of creating one', (tester) async {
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
      expect(
        await app.database.select(app.database.places).get(),
        hasLength(2),
      );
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
  });

  group('places inside places', () {
    testWidgets('US1-1: opening Garage and creating Shelf 2 makes it inside '
        'Garage and gives it to the item', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await pumpApp(tester, app: app);
      await recordItem(tester);
      await openPlaceSheet(tester);

      await openInSheet(tester, 'Garage');
      expect(inSheet(find.text('Garage')), findsWidgets, reason: 'header');
      await tester.enterText(placeField(), 'Shelf 2');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create "Shelf 2" in Garage'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Garage › Shelf 2'), findsOneWidget);
      final shelf = await (app.database.select(
        app.database.places,
      )..where((t) => t.name.equals('Shelf 2'))).getSingle();
      expect(shelf.parentId, 'Garage');
      expect((await onlyItem(app)).placeId, shelf.id);
    });

    testWidgets('an open place shows its places, and back returns', (
      tester,
    ) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 'Shelf', 2, parent: 'Garage');
      await addPlace(app, 'Attic', 3);
      await pumpApp(tester, app: app);
      await recordItem(tester);
      await openPlaceSheet(tester);

      await openInSheet(tester, 'Garage');
      expect(inAllPlaces(find.text('Shelf')), findsOneWidget);
      expect(inAllPlaces(find.text('Attic')), findsNothing);

      await tester.tap(inSheet(find.byTooltip('Back')));
      await tester.pumpAndSettle();
      expect(inAllPlaces(find.text('Attic')), findsOneWidget);
      expect(inAllPlaces(find.text('Shelf')), findsNothing);
    });

    testWidgets('the open place itself can be chosen', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 'Shelf', 2, parent: 'Garage');
      await addPlace(app, 'Attic', 3);
      await pumpApp(tester, app: app);
      await recordItem(tester); // in Attic
      await openPlaceSheet(tester);
      await openInSheet(tester, 'Garage');

      await tester.tap(find.text('Choose Garage'));
      await tester.pumpAndSettle();

      expect((await onlyItem(app)).placeId, 'Garage');
    });

    testWidgets('US1-4: two Box 1 under different places both show, each '
        'with its path', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 'Attic', 2);
      await addPlace(app, 'g1', 3, name: 'Box 1', parent: 'Garage');
      await addPlace(app, 'a1', 4, name: 'Box 1', parent: 'Attic');
      await pumpApp(tester, app: app);
      await recordItem(tester);
      await openPlaceSheet(tester);

      await tester.enterText(placeField(), 'box 1');
      await tester.pumpAndSettle();

      expect(inSheet(find.text('Garage › Box 1')), findsOneWidget);
      expect(inSheet(find.text('Attic › Box 1')), findsOneWidget);
    });

    testWidgets('US1-5: typing an existing name inside Garage offers it and '
        'no Create row', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 'g1', 2, name: 'Box 1', parent: 'Garage');
      await pumpApp(tester, app: app);
      await recordItem(tester);
      await openPlaceSheet(tester);
      await openInSheet(tester, 'Garage');

      await tester.enterText(placeField(), 'box 1');
      await tester.pumpAndSettle();

      expect(find.textContaining('Create'), findsNothing);
      expect(inSheet(find.text('Garage › Box 1')), findsOneWidget);
    });

    testWidgets('typing matches any name of the path', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 's', 2, name: 'Shelf 2', parent: 'Garage');
      await addPlace(app, 'Attic', 3);
      await pumpApp(tester, app: app);
      await recordItem(tester);
      await openPlaceSheet(tester);

      await tester.enterText(placeField(), 'garage');
      await tester.pumpAndSettle();

      expect(inSheet(find.text('Garage')), findsOneWidget);
      expect(inSheet(find.text('Garage › Shelf 2')), findsOneWidget);
      expect(inSheet(find.text('Attic')), findsNothing);
    });
  });

  group('recent places', () {
    testWidgets('US2-2: up to 5 recent places with their paths come before '
        'all places', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 's', 9, name: 'Shelf 2', parent: 'Garage');
      for (var i = 2; i <= 7; i++) {
        await addPlace(app, 'Room $i', i);
      }
      await pumpApp(tester, app: app);
      await recordItem(tester); // in Shelf 2, the latest used
      await openPlaceSheet(tester);

      expect(inRecent(find.byType(ListTile)), findsNWidgets(5));
      expect(inRecent(find.text('Garage › Shelf 2')), findsOneWidget);
      final tops = [
        for (final name in ['Garage › Shelf 2', 'Room 7', 'Room 6'])
          tester.getTopLeft(inRecent(find.text(name))).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(
        tester.getTopLeft(find.text('Recent')).dy,
        lessThan(tester.getTopLeft(find.text('All places')).dy),
      );
    });

    testWidgets('US2-1: moving an item to a recent nested place takes 3 taps '
        'from home', (tester) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 's', 2, name: 'Shelf 2', parent: 'Garage');
      await addPlace(app, 'Cellar', 3);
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
      await tester.tap(inRecent(find.text('Garage › Shelf 2')));
      taps++;
      await tester.pumpAndSettle();

      expect(taps, lessThanOrEqualTo(3));
      expect((await onlyItem(app)).placeId, 's');
      expect(find.text('Garage › Shelf 2'), findsOneWidget);
    });

    testWidgets('US2-3: the next item goes where an item was moved', (
      tester,
    ) async {
      final app = TestApp();
      await addPlace(app, 'Garage', 1);
      await addPlace(app, 'Cellar', 2);
      await pumpApp(tester, app: app);
      await recordItem(tester); // in Cellar
      await openPlaceSheet(tester);
      await tester.tap(inRecent(find.text('Garage')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await recordItem(tester);

      expect(find.text('Garage'), findsOneWidget);
    });
  });
}
