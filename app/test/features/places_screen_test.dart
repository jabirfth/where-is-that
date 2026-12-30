import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/pump_app.dart';

void main() {
  /// Garage › Shelf 2 › Box 3 holding Scarf; Drill in Garage; Cellar holding
  /// Lamp; Attic, empty.
  Future<({TestApp app, PlaceRepository places, Map<String, String> ids})>
  sampleApp() async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    final places = PlaceRepository(app.database, now: app.clock.call);
    final garage = await places.findOrCreate('Garage');
    final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);
    final box = await places.findOrCreate('Box 3', parentId: shelf.id);
    final cellar = await places.findOrCreate('Cellar');
    final attic = await places.findOrCreate('Attic');
    for (final (name, placeId) in [
      ('Scarf', box.id),
      ('Lamp', cellar.id),
      ('Drill', garage.id),
    ]) {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      await items.rename(id, name);
      await items.move(id, placeId);
    }
    return (
      app: app,
      places: places,
      ids: {
        'Garage': garage.id,
        'Shelf 2': shelf.id,
        'Box 3': box.id,
        'Cellar': cellar.id,
        'Attic': attic.id,
      },
    );
  }

  Future<Place> stored(TestApp app, String id) => (app.database.select(
    app.database.places,
  )..where((t) => t.id.equals(id))).getSingle();

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openPlaces(WidgetTester tester) =>
      tapAndSettle(tester, find.byTooltip('Places'));

  /// Opens each place of [path] from the Places screen.
  Future<void> openPath(WidgetTester tester, List<String> path) async {
    await openPlaces(tester);
    for (final name in path) {
      await tapAndSettle(tester, find.widgetWithText(ListTile, name));
    }
  }

  Future<void> chooseInMenu(WidgetTester tester, String action) async {
    await tapAndSettle(
      tester,
      find.byTooltip('Rename, move or remove this place'),
    );
    await tapAndSettle(tester, find.text(action));
  }

  Future<void> goHome(WidgetTester tester) async {
    while (find.byTooltip('Places').evaluate().isEmpty) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  }

  testWidgets('the Places button lists the top-level places, and a place '
      'opens on its places', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);

    await openPlaces(tester);
    expect(find.widgetWithText(ListTile, 'Garage'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Cellar'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Shelf 2'), findsNothing);

    await tapAndSettle(tester, find.widgetWithText(ListTile, 'Garage'));
    expect(find.widgetWithText(ListTile, 'Shelf 2'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Cellar'), findsNothing);
  });

  testWidgets('US3-1: renaming Box 3 changes the paths at once and search '
      'finds the new name', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Garage', 'Shelf 2', 'Box 3']);

    await chooseInMenu(tester, 'Rename');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Winter clothes',
    );
    await tapAndSettle(tester, find.text('Save'));

    expect(find.text('Winter clothes'), findsWidgets);
    await goHome(tester);
    expect(find.text('Garage › Shelf 2 › Winter clothes'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'winter');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Scarf'), findsOneWidget);
  });

  testWidgets('US3-2: a rename to the name of a sibling is refused with a '
      'message', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Cellar']);

    await chooseInMenu(tester, 'Rename');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      ' garage',
    );
    await tapAndSettle(tester, find.text('Save'));

    expect(
      find.text('There is already a place called "Garage" there.'),
      findsOneWidget,
    );
    expect((await stored(s.app, s.ids['Cellar']!)).name, 'Cellar');
  });

  testWidgets('US3-3 and US3-4: moving Shelf 2 into Cellar moves what it '
      'holds; it and its places are not offered', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Garage', 'Shelf 2']);

    await chooseInMenu(tester, 'Move');
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Top level')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Shelf 2')),
      findsNothing,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Box 3')),
      findsNothing,
    );
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('allPlaces')),
        matching: find.text('Cellar'),
      ),
    );

    expect((await stored(s.app, s.ids['Shelf 2']!)).parentId, s.ids['Cellar']);
    await goHome(tester);
    expect(find.text('Cellar › Shelf 2 › Box 3'), findsOneWidget);
  });

  testWidgets('moving a place to the top level', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Garage', 'Shelf 2']);

    await chooseInMenu(tester, 'Move');
    await tapAndSettle(tester, find.text('Top level'));

    expect((await stored(s.app, s.ids['Shelf 2']!)).parentId, isNull);
  });

  testWidgets('US3-5 and US3-6: removing a place needs no confirmation, '
      'moves its contents up and can be undone', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Garage', 'Shelf 2']);

    await chooseInMenu(tester, 'Remove');

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Place removed'), findsOneWidget);
    expect(
      find.widgetWithText(ListTile, 'Box 3'),
      findsOneWidget,
      reason: 'back in Garage, which now holds Box 3',
    );
    expect((await stored(s.app, s.ids['Box 3']!)).parentId, s.ids['Garage']);

    await tapAndSettle(tester, find.text('Undo'));

    expect((await stored(s.app, s.ids['Shelf 2']!)).deletedAt, isNull);
    expect((await stored(s.app, s.ids['Box 3']!)).parentId, s.ids['Shelf 2']);
    expect(find.widgetWithText(ListTile, 'Shelf 2'), findsOneWidget);
  });

  testWidgets('US3-7: once the message is gone the contents stay one level '
      'up, also after a restart', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Garage', 'Shelf 2', 'Box 3']);

    await chooseInMenu(tester, 'Remove');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(find.text('Place removed'), findsNothing);
    await tester.pumpWidget(const SizedBox()); // the app closes
    await pumpApp(tester, app: s.app); // and opens on the same data
    expect(find.text('Garage › Shelf 2'), findsOneWidget);
    expect((await stored(s.app, s.ids['Box 3']!)).deletedAt, isNotNull);
  });

  testWidgets('a new undo replaces the earlier one', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await openPath(tester, ['Attic']);
    await chooseInMenu(tester, 'Remove');
    await tapAndSettle(tester, find.widgetWithText(ListTile, 'Cellar'));

    await chooseInMenu(tester, 'Remove');

    expect(find.text('Place removed'), findsOneWidget);
    await tapAndSettle(tester, find.text('Undo'));
    expect((await stored(s.app, s.ids['Cellar']!)).deletedAt, isNull);
    expect((await stored(s.app, s.ids['Attic']!)).deletedAt, isNotNull);
  });

  group('what a place holds', () {
    testWidgets('US5-1: a place shows its places first, then its items', (
      tester,
    ) async {
      final s = await sampleApp();
      await pumpApp(tester, app: s.app);

      await openPath(tester, ['Garage']);

      final shelf = find.widgetWithText(ListTile, 'Shelf 2');
      final drill = find.widgetWithText(ListTile, 'Drill');
      expect(shelf, findsOneWidget);
      expect(drill, findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Scarf'), findsNothing);
      expect(
        tester.getTopLeft(shelf).dy,
        lessThan(tester.getTopLeft(drill).dy),
      );
    });

    testWidgets('US5-2: tapping an item opens it, tapping a place opens it', (
      tester,
    ) async {
      final s = await sampleApp();
      await pumpApp(tester, app: s.app);
      await openPath(tester, ['Garage']);

      await tapAndSettle(tester, find.widgetWithText(ListTile, 'Shelf 2'));
      await tapAndSettle(tester, find.widgetWithText(ListTile, 'Box 3'));
      expect(find.widgetWithText(ListTile, 'Scarf'), findsOneWidget);

      await tapAndSettle(tester, find.widgetWithText(ListTile, 'Scarf'));
      expect(find.text('Garage › Shelf 2 › Box 3'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Scarf'), findsOneWidget);
    });

    testWidgets('US5-4: a touch and hold on an item starts selection; the '
        'items can be moved', (tester) async {
      final s = await sampleApp();
      await pumpApp(tester, app: s.app);
      await openPath(tester, ['Garage']);

      await tester.longPress(find.widgetWithText(ListTile, 'Drill'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tapAndSettle(tester, find.byTooltip('Move'));
      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('allPlaces')),
          matching: find.text('Attic'),
        ),
      );

      expect(find.text('1 selected'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Drill'), findsNothing);
      expect(find.text('1 item moved'), findsOneWidget);

      await tester.longPress(find.widgetWithText(ListTile, 'Shelf 2'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsNothing, reason: 'places only open');
    });

    testWidgets('Back ends the selection and stays on the place', (
      tester,
    ) async {
      final s = await sampleApp();
      await pumpApp(tester, app: s.app);
      await openPath(tester, ['Garage']);
      await tester.longPress(find.widgetWithText(ListTile, 'Drill'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('1 selected'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Drill'), findsOneWidget);
    });

    testWidgets('US5-5: an empty place says so', (tester) async {
      final s = await sampleApp();
      await pumpApp(tester, app: s.app);

      await openPath(tester, ['Attic']);

      expect(find.text('This place is empty'), findsOneWidget);
    });
  });
}
