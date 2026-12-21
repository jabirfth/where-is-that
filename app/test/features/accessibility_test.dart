import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';

import '../support/pump_app.dart';

void main() {
  /// An app with two items, one named in a place, one without either.
  Future<TestApp> sampleApp() async {
    final app = TestApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    final places = PlaceRepository(app.database, now: app.clock.call);
    await items.record(const PickedPhoto('/a.jpg'));
    final id = await items.record(const PickedPhoto('/b.jpg'));
    await items.rename(id, 'Christmas decorations for the tree');
    await items.move(id, (await places.findOrCreate('Attic, box 3')).id);
    return app;
  }

  /// The three places a user goes: home, item screen, place sheet.
  final screens = <String, Future<void> Function(WidgetTester)>{
    'home': (tester) async {},
    'item screen': (tester) async {
      await tester.tap(find.text('Christmas decorations for the tree'));
      await tester.pumpAndSettle();
    },
    'place sheet': (tester) async {
      await tester.tap(find.text('Christmas decorations for the tree'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attic, box 3'));
      await tester.pumpAndSettle();
    },
  };

  for (final MapEntry(key: screen, value: open) in screens.entries) {
    for (final brightness in Brightness.values) {
      testWidgets('$screen: readable in the ${brightness.name} theme', (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await pumpApp(tester, app: await sampleApp());
        await open(tester);

        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    testWidgets('$screen: buttons are labelled and large enough', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, app: await sampleApp());
      await open(tester);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('$screen: usable at the largest text size on a small phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, app: await sampleApp());
      await open(tester);

      expect(tester.takeException(), isNull, reason: 'no overflow');
      // Text that is not meant to be shortened is shown whole.
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        if (paragraph.overflow == TextOverflow.ellipsis) continue;
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: paragraph.text.toPlainText(),
        );
      }
    });
  }

  testWidgets('the photo on the item screen is described', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, app: await sampleApp());
    await tester.tap(find.text('Christmas decorations for the tree'));
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel('Photo of Christmas decorations for the tree'),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
