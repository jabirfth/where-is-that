import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/photo_source.dart';

import '../support/pump_app.dart';

void main() {
  Future<List<Item>> storedItems(TestApp app) =>
      app.database.select(app.database.items).get();

  Finder nameField() => find.widgetWithText(TextField, 'Name');

  testWidgets('US1-1: one tap in the app records the item and opens it, '
      'with no keyboard', (tester) async {
    final app = await pumpApp(tester);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(app.source.cameraCalls, 1);
    expect(await storedItems(app), hasLength(1));
    expect(nameField(), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('US1-2: a new item goes to the place used last', (tester) async {
    final app = TestApp();
    await app.database
        .into(app.database.places)
        .insert(
          const Place(
            id: 'garage',
            name: 'Garage shelf',
            nameKey: 'garage shelf',
            lastUsedAt: 1,
            updatedAt: 1,
            nameAt: 1,
            parentAt: 1,
            deletedChangedAt: 1,
          ),
        );
    await pumpApp(tester, app: app);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Garage shelf'), findsOneWidget);
    expect((await storedItems(app)).single.placeId, 'garage');
  });

  testWidgets('US1-3: the first item shows "No place"', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('No place'), findsOneWidget);
  });

  testWidgets('US1-4: the name is kept without a save button', (tester) async {
    final app = await pumpApp(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(nameField(), 'Spare keys');
    await tester.pump(const Duration(seconds: 1));

    expect((await storedItems(app)).single.name, 'Spare keys');
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('US1-4: a name typed just before leaving is kept', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(nameField(), 'Drill');
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect((await storedItems(app)).single.name, 'Drill');
  });

  testWidgets('US1-5: an item can be recorded from the gallery', (
    tester,
  ) async {
    final app = await pumpApp(tester);

    await tester.tap(find.byTooltip('Add from gallery'));
    await tester.pumpAndSettle();

    expect(app.source.galleryCalls, 1);
    expect(app.source.cameraCalls, 0);
    expect(await storedItems(app), hasLength(1));
    expect(nameField(), findsOneWidget);
  });

  testWidgets('US1-6: cancelling the camera records nothing', (tester) async {
    final app = TestApp();
    app.source.nextPhoto = null;
    await pumpApp(tester, app: app);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(await storedItems(app), isEmpty);
    expect(find.text('Nothing recorded yet'), findsOneWidget);
  });

  testWidgets('no camera app: a message, and the gallery still works', (
    tester,
  ) async {
    final app = TestApp();
    app.source.cameraMissing = true;
    await pumpApp(tester, app: app);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No camera app'), findsOneWidget);
    expect(await storedItems(app), isEmpty);

    await tester.tap(find.byTooltip('Add from gallery'));
    await tester.pumpAndSettle();
    expect(await storedItems(app), hasLength(1));
  });

  testWidgets('short of storage: a message and no item', (tester) async {
    final app = TestApp();
    app.photos.fail = true;
    await pumpApp(tester, app: app);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.textContaining('short of storage'), findsOneWidget);
    expect(await storedItems(app), isEmpty);
  });

  testWidgets('a photo confirmed while the app was stopped is recorded', (
    tester,
  ) async {
    final app = TestApp();
    app.source.lostPhoto = const PickedPhoto('/camera/lost.jpg');
    await pumpApp(tester, app: app);

    expect(await storedItems(app), hasLength(1));
    expect(nameField(), findsOneWidget);
  });
}
