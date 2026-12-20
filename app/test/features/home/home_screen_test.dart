import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/app.dart';

void main() {
  testWidgets('opens on the name and the empty message', (tester) async {
    await tester.pumpWidget(const WhereIsThatApp());
    await tester.pumpAndSettle();

    expect(find.text('Where Is That'), findsOneWidget);
    expect(find.text('Deliberately wrong text'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('follows the ${brightness.name} theme and stays readable', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(const WhereIsThatApp());
      await tester.pumpAndSettle();

      final context = tester.element(find.text('Nothing recorded yet'));
      expect(Theme.of(context).brightness, brightness);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('shows all text at the largest size on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const WhereIsThatApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    const screen = Rect.fromLTWH(0, 0, 320, 480);
    for (final text in ['Where Is That', 'Nothing recorded yet']) {
      final finder = find.text(text);
      final box = tester.getRect(finder);
      expect(screen.contains(box.topLeft), isTrue, reason: text);
      expect(screen.contains(box.bottomRight), isTrue, reason: text);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: finder, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
      expect(
        paragraph.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(paragraph.size.width),
        reason: '"$text" has a word that is cut off',
      );
    }
  });
}
