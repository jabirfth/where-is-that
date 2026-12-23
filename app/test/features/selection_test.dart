import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/pump_app.dart';

void main() {
  /// Items "Thing 0" to "Thing 11": even ones in Garage, odd ones in Cellar.
  /// Attic › Box 1 exists and is the place used last.
  Future<({TestApp app, String box, String garage, String cellar})>
  sampleApp() async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    final places = PlaceRepository(app.database, now: app.clock.call);
    final garage = await places.findOrCreate('Garage');
    final cellar = await places.findOrCreate('Cellar');
    for (var i = 0; i < 12; i++) {
      final id = await items.record(const PickedPhoto('/a.jpg'));
      await items.rename(id, 'Thing $i');
      await items.move(id, (i.isEven ? garage : cellar).id);
    }
    final attic = await places.findOrCreate('Attic');
    final box = await places.findOrCreate('Box 1', parentId: attic.id);
    return (app: app, box: box.id, garage: garage.id, cellar: cellar.id);
  }

  Finder tile(String name) => find.widgetWithText(ListTile, name);

  Future<Item> stored(TestApp app, String name) => (app.database.select(
    app.database.items,
  )..where((t) => t.name.equals(name))).getSingle();

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, String name) async {
    await tester.longPress(tile(name));
    await tester.pumpAndSettle();
  }

  Finder inRecent(Finder finder) => find.descendant(
    of: find.byKey(const ValueKey('recentPlaces')),
    matching: finder,
  );

  testWidgets('US4-1 and US4-2: a touch and hold starts selection, taps add '
      'and remove items', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);

    await hold(tester, 'Thing 11');
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byTooltip('Move'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsOneWidget);

    await tapAndSettle(tester, tile('Thing 10'));
    await tapAndSettle(tester, tile('Thing 9'));
    expect(find.text('3 selected'), findsOneWidget);
    await tapAndSettle(tester, tile('Thing 10'));
    expect(find.text('2 selected'), findsOneWidget);
    expect(tester.widget<ListTile>(tile('Thing 9')).selected, isTrue);
    expect(tester.widget<ListTile>(tile('Thing 10')).selected, isFalse);
    expect(find.byType(BackButton), findsNothing, reason: 'still on home');
  });

  testWidgets('US4-3 and US4-4: moving the selection, then undo puts each '
      'item back', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await hold(tester, 'Thing 11'); // Cellar
    await tapAndSettle(tester, tile('Thing 10')); // Garage

    await tapAndSettle(tester, find.byTooltip('Move'));
    await tapAndSettle(tester, inRecent(find.text('Attic › Box 1')));

    expect(find.text('2 selected'), findsNothing, reason: 'selection ended');
    expect(find.text('2 items moved'), findsOneWidget);
    expect((await stored(s.app, 'Thing 11')).placeId, s.box);
    expect((await stored(s.app, 'Thing 10')).placeId, s.box);
    expect(
      find.descendant(
        of: tile('Thing 11'),
        matching: find.text('Attic › Box 1'),
      ),
      findsOneWidget,
    );

    await tapAndSettle(tester, find.text('Undo'));

    expect((await stored(s.app, 'Thing 11')).placeId, s.cellar);
    expect((await stored(s.app, 'Thing 10')).placeId, s.garage);
  });

  testWidgets('US4-5: Close or Back ends selection without change', (
    tester,
  ) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);

    await hold(tester, 'Thing 11');
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Where Is That'), findsOneWidget);

    await hold(tester, 'Thing 11');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Where Is That'), findsOneWidget);
    expect((await stored(s.app, 'Thing 11')).placeId, s.cellar);
  });

  testWidgets('US4-6 and US4-7: deleting the selection, undo brings all '
      'back; once the message is gone they are gone', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await hold(tester, 'Thing 11');
    await tapAndSettle(tester, tile('Thing 10'));
    await tapAndSettle(tester, tile('Thing 9'));

    await tapAndSettle(tester, find.byTooltip('Delete'));

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('3 items deleted'), findsOneWidget);
    expect(tile('Thing 11'), findsNothing);
    await tapAndSettle(tester, find.text('Undo'));
    expect(tile('Thing 11'), findsOneWidget);
    expect(tile('Thing 9'), findsOneWidget);

    await hold(tester, 'Thing 11');
    await tapAndSettle(tester, tile('Thing 10'));
    await tapAndSettle(tester, find.byTooltip('Delete'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(find.text('2 items deleted'), findsNothing);
    final named = await (s.app.database.select(
      s.app.database.items,
    )..where((t) => t.name.equals('Thing 11'))).get();
    expect(named, isEmpty, reason: 'name cleared once the delete is final');
    expect(s.app.photos.saved, hasLength(10));
  });

  testWidgets('a search keeps only the selected items still listed', (
    tester,
  ) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    await hold(tester, 'Thing 11'); // Cellar
    await tapAndSettle(tester, tile('Thing 10')); // Garage

    await tester.enterText(find.byType(TextField), 'garage');
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Move'));
    await tapAndSettle(tester, inRecent(find.text('Attic › Box 1')));

    expect((await stored(s.app, 'Thing 10')).placeId, s.box);
    expect((await stored(s.app, 'Thing 11')).placeId, s.cellar);
  });

  testWidgets('SC-002: moving 10 items takes at most 14 taps', (tester) async {
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);
    var taps = 0;

    await hold(tester, 'Thing 11');
    taps++;
    for (var i = 10; i >= 2; i--) {
      await tester.ensureVisible(tile('Thing $i'));
      await tapAndSettle(tester, tile('Thing $i'));
      taps++;
    }
    expect(find.text('10 selected'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Move'));
    taps++;
    await tapAndSettle(tester, inRecent(find.text('Attic › Box 1')));
    taps++;

    expect(taps, lessThanOrEqualTo(14));
    for (var i = 2; i <= 11; i++) {
      expect((await stored(s.app, 'Thing $i')).placeId, s.box);
    }
  });

  testWidgets('screen readers can select with an action and hear the state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final s = await sampleApp();
    await pumpApp(tester, app: s.app);

    final node = tester.getSemantics(tile('Thing 11'));
    final select = node.getSemanticsData().customSemanticsActionIds!;
    expect(select, isNotEmpty);
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      select.first,
    );
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
    expect(
      tester.getSemantics(tile('Thing 11')),
      isSemantics(isSelected: true, hasSelectedState: true),
    );
    semantics.dispose();
  });
}
