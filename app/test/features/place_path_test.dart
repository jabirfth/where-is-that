import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/features/common/place_path.dart';
import 'package:whereisthat/l10n/app_localizations.dart';

void main() {
  const path = ['Garage', 'Shelf 2', 'Box 3'];

  Future<void> pumpPath(
    WidgetTester tester,
    List<String> path, {
    double width = 400,
    bool wrap = false,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: PlacePath(path, wrap: wrap),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('joins the names with " › "', (tester) async {
    await pumpPath(tester, path);
    expect(find.text('Garage › Shelf 2 › Box 3'), findsOneWidget);
  });

  testWidgets('an empty path shows "No place"', (tester) async {
    await pumpPath(tester, const []);
    expect(find.text('No place'), findsOneWidget);
  });

  testWidgets('when too narrow, drops names from the start', (tester) async {
    await pumpPath(tester, path, width: 130);

    final shown = tester.widget<Text>(find.byType(Text)).data!;
    expect(shown, startsWith('… › '));
    expect(shown, endsWith('Box 3'));
    expect(shown, isNot(contains('Garage')));
  });

  testWidgets('keeps the last name at the largest text size', (tester) async {
    await pumpPath(tester, path, width: 200, textScale: 2);

    final shown = tester.widget<Text>(find.byType(Text)).data!;
    expect(shown, endsWith('Box 3'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('with wrap, every name is shown', (tester) async {
    await pumpPath(tester, path, width: 80, wrap: true);
    expect(find.text('Garage › Shelf 2 › Box 3'), findsOneWidget);
  });

  testWidgets('screen readers hear the names in order, separated by commas', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpPath(tester, path, width: 130);

    expect(find.bySemanticsLabel('Garage, Shelf 2, Box 3'), findsOneWidget);
    semantics.dispose();
  });
}
