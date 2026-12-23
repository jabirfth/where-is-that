import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/pump_app.dart';

void main() {
  /// Records items before the app starts: name and place.
  Future<TestApp> appWith(List<(String?, String?)> entries) async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    final places = PlaceRepository(app.database, now: app.clock.call);
    for (final (name, place) in entries) {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      if (name != null) await items.rename(id, name);
      if (place != null) {
        await items.move(id, (await places.findOrCreate(place)).id);
      }
    }
    return app;
  }

  Finder searchField() =>
      find.widgetWithText(TextField, 'Search names and places');

  Future<void> search(WidgetTester tester, String text) async {
    await tester.tap(searchField());
    await tester.enterText(searchField(), text);
    await tester.pumpAndSettle();
  }

  // Recorded in this order; only the first one has no place, since each
  // new item goes to the place used last.
  final sample = <(String?, String?)>[
    ('Passport', null),
    ('Screwdriver set', 'Garage shelf'),
    ('Décorations de Noël', 'Attic'),
    ('Drill', 'Garage shelf'),
    (null, 'Garage shelf'),
  ];

  testWidgets('US3-1: typing part of a name shows it with photo and place', (
    tester,
  ) async {
    await pumpApp(tester, app: await appWith(sample));

    await search(tester, 'scre');

    final tile = find.widgetWithText(ListTile, 'Screwdriver set');
    expect(tile, findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text('Garage shelf')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(find.text('Drill'), findsNothing);
  });

  testWidgets('US3-2: accents and capitals are ignored', (tester) async {
    await pumpApp(tester, app: await appWith(sample));

    await search(tester, 'decor');

    expect(find.text('Décorations de Noël'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
  });

  testWidgets('US3-3: typing a place shows all its items', (tester) async {
    await pumpApp(tester, app: await appWith(sample));

    await search(tester, 'garage');

    expect(find.byType(ListTile), findsNWidgets(3));
    expect(find.text('Screwdriver set'), findsOneWidget);
    expect(find.text('Drill'), findsOneWidget);
    expect(find.text('Unnamed item'), findsOneWidget);
  });

  testWidgets('US3-4: with an empty field, recent items come newest first', (
    tester,
  ) async {
    await pumpApp(tester, app: await appWith(sample));

    final titles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title! as Text).data)
        .toList();
    expect(titles, [
      'Unnamed item',
      'Drill',
      'Décorations de Noël',
      'Screwdriver set',
      'Passport',
    ]);
  });

  testWidgets('US3-5: a message says when nothing matches', (tester) async {
    await pumpApp(tester, app: await appWith(sample));

    await search(tester, 'xyz');

    expect(find.text('Nothing found'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('US3-6: tapping a result opens the item', (tester) async {
    await pumpApp(tester, app: await appWith(sample));
    await search(tester, 'drill');

    await tester.tap(find.text('Drill'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
    expect(find.text('Garage shelf'), findsOneWidget);
  });

  testWidgets('finding takes 1 tap plus typing', (tester) async {
    await pumpApp(tester, app: await appWith(sample));
    var taps = 0;

    await tester.tap(searchField());
    taps++;
    await tester.enterText(searchField(), 'pass');
    await tester.pumpAndSettle();

    expect(taps, 1);
    expect(find.text('Passport'), findsOneWidget);
  });

  testWidgets('items with no name or place say so', (tester) async {
    await pumpApp(tester, app: await appWith(sample));

    expect(find.text('Unnamed item'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Passport'),
        matching: find.text('No place'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('long names are shortened on one line', (tester) async {
    final long = 'Very long name ' * 6;
    await pumpApp(tester, app: await appWith([(long.trim(), 'Attic')]));

    final title = tester.widget<Text>(find.text(long.trim()));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
  });

  testWidgets('clearing the search shows the recent items again', (
    tester,
  ) async {
    await pumpApp(tester, app: await appWith(sample));
    await search(tester, 'xyz');

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.byType(ListTile), findsNWidgets(5));
  });

  group('nested places', () {
    /// One item named Scarf in Garage › Shelf 2 › Box 3, one Drill in Garage
    /// and one Hat in Attic.
    Future<TestApp> nestedApp() async {
      final app = TestApp();
      final items = ItemRepository(
        app.database,
        app.photos,
        now: app.clock.call,
      );
      final places = PlaceRepository(app.database, now: app.clock.call);
      final garage = await places.findOrCreate('Garage');
      final shelf = await places.findOrCreate('Shelf 2', parentId: garage.id);
      final box = await places.findOrCreate('Box 3', parentId: shelf.id);
      final attic = await places.findOrCreate('Attic');
      for (final (name, placeId) in [
        ('Scarf', box.id),
        ('Drill', garage.id),
        ('Hat', attic.id),
      ]) {
        final id = await items.record(const PickedPhoto('/a.jpg'));
        await items.rename(id, name);
        await items.move(id, placeId);
      }
      return app;
    }

    testWidgets('US1-2: the full path shows in the recent items, results '
        'and on the item screen', (tester) async {
      await pumpApp(tester, app: await nestedApp());
      const path = 'Garage › Shelf 2 › Box 3';
      final scarf = find.widgetWithText(ListTile, 'Scarf');

      expect(
        find.descendant(of: scarf, matching: find.text(path)),
        findsOneWidget,
      );

      await search(tester, 'scarf');
      expect(
        find.descendant(of: scarf, matching: find.text(path)),
        findsOneWidget,
      );

      await tester.tap(scarf);
      await tester.pumpAndSettle();
      expect(find.text(path), findsOneWidget);
    });

    testWidgets('US1-6: searching a place finds the items inside it, '
        'at any depth', (tester) async {
      await pumpApp(tester, app: await nestedApp());

      await search(tester, 'garage');

      expect(find.widgetWithText(ListTile, 'Scarf'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Drill'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Hat'), findsNothing);
    });
  });
}
