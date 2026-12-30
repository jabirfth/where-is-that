import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/providers.dart';

import '../support/fake_backup.dart';
import '../support/pump_app.dart';

/// User Stories 1 and 3 of specs/007-export-import-release/spec.md.
void main() {
  late FakeExporter exporter;

  Future<TestApp> openSettings(WidgetTester tester, {bool items = true}) async {
    final app = TestApp();
    exporter = FakeExporter();
    app.extraOverrides.add(exporterProvider.overrideWithValue(exporter));
    if (items) {
      await ItemRepository(
        app.database,
        app.photos,
        now: app.clock.call,
      ).record(const PickedPhoto('/a.jpg'));
    }
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Export'), 300);
    return app;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('SC-005: Settings, Export, Make file, Share: 3 taps', (
    tester,
  ) async {
    final app = await openSettings(tester);
    await tapText(tester, 'Export'); // 1
    await tapText(tester, 'Make file'); // 2
    expect(find.textContaining('The file is ready'), findsOneWidget);
    await tapText(tester, 'Share'); // 3
    expect(app.sharedFiles.single.path, endsWith('.wit'));
  });

  testWidgets('Save to phone sends the file as a stream', (tester) async {
    final app = await openSettings(tester);
    await tapText(tester, 'Export');
    await tapText(tester, 'Make file');
    await tapText(tester, 'Save to phone');
    expect(app.savedFiles, ['where-is-that-2026-12-30.wit']);
    expect(find.text('File saved.'), findsOneWidget);
  });

  testWidgets('US1-1: counts, the photo choice and the size', (tester) async {
    await openSettings(tester);
    await tapText(tester, 'Export');
    expect(find.text('The file will hold:'), findsOneWidget);
    expect(find.textContaining('3 items'), findsOneWidget);
    expect(find.textContaining('2 places'), findsOneWidget);
    expect(find.textContaining('4 photos'), findsOneWidget);
    // Compressed by default, with its size.
    final compressed = find.widgetWithText(
      RadioListTile<PhotoChoice>,
      'Compressed, as in the cloud',
    );
    expect(
      tester
          .widget<RadioGroup<PhotoChoice>>(find.byType(RadioGroup<PhotoChoice>))
          .groupValue,
      PhotoChoice.compressed,
    );
    expect(compressed, findsOneWidget);
    expect(find.text('Size: about 2 MB'), findsOneWidget);

    await tapText(tester, 'As kept on this phone');
    expect(exporter.plans.last, PhotoChoice.original);
    expect(find.text('Size: about 21 MB'), findsOneWidget);

    await tapText(tester, 'Make file');
    expect(exporter.runs.single.choice, PhotoChoice.original);
  });

  testWidgets('missing photos are counted', (tester) async {
    await openSettings(tester);
    exporter.missing = 2;
    await tapText(tester, 'Export');
    expect(
      find.text('2 photos are not on this phone and will be left out.'),
      findsOneWidget,
    );
  });

  testWidgets('FR-006: the warning shows while protection is off', (
    tester,
  ) async {
    await openSettings(tester);
    await tapText(tester, 'Export');
    const warning =
        'This file is not protected: anyone who gets it can see your items, '
        'places and photos.';
    expect(find.text(warning), findsOneWidget);
    await tapText(tester, 'Make file');
    // Said again before the file leaves the phone.
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets('US1-2: progress, then Cancel keeps no file', (tester) async {
    final app = await openSettings(tester);
    await tapText(tester, 'Export');
    exporter.hold = Completer<void>();
    await tester.tap(find.text('Make file'));
    await tester.pump();
    expect(find.text('Making the file: 25%'), findsOneWidget);
    expect(find.text('You can keep using the app meanwhile.'), findsOneWidget);

    // The export goes on while the owner leaves; Settings shows it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Export running: 25%'), findsOneWidget);
    await tapText(tester, 'Export');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    exporter.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Export cancelled. No file was kept.'), findsOneWidget);
    expect(app.sharedFiles, isEmpty);
    await tapText(tester, 'Make another file');
    expect(find.text('Make file'), findsOneWidget);
  });

  testWidgets('no space: says how much is needed', (tester) async {
    await openSettings(tester);
    await tapText(tester, 'Export');
    exporter.failure = const NotEnoughSpace(needed: 80 << 20, free: 1);
    await tapText(tester, 'Make file');
    expect(
      find.text(
        'Not enough space on this phone: about 80 MB free space is needed.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('US1-5: with no items, Export is shown but disabled', (
    tester,
  ) async {
    await openSettings(tester, items: false);
    final tile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Export'),
    );
    expect(tile.enabled, isFalse);
    expect(find.text('Nothing to export yet'), findsOneWidget);
  });

  testWidgets('shown without a cloud account', (tester) async {
    final app = TestApp();
    app.account.supported = false;
    app.extraOverrides.add(exporterProvider.overrideWithValue(FakeExporter()));
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Import'), 300);
    expect(find.text('Export and import'), findsOneWidget);
  });

  group('US3: protection', () {
    testWidgets('the switch opens the passphrase screen with its intro', (
      tester,
    ) async {
      await openSettings(tester);
      await tapText(tester, 'Export');
      await tapText(tester, 'Protect with a passphrase');
      expect(find.text('Protect the file'), findsOneWidget);
      expect(find.textContaining('cannot be recovered'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'short');
      await tester.enterText(find.byType(TextField).at(1), 'short');
      await tapText(tester, 'Next');
      expect(find.text('Protect the file'), findsOneWidget, reason: 'refused');
      await tester.enterText(find.byType(TextField).at(0), 'a long passphrase');
      await tester.enterText(find.byType(TextField).at(1), 'a long passphrase');
      await tapText(tester, 'Next');

      // Back on the export screen: the warning gives way to the note.
      expect(find.textContaining('This file is not protected'), findsNothing);
      expect(
        find.textContaining('cannot be opened without the passphrase'),
        findsOneWidget,
      );
      await tapText(tester, 'Make file');
      expect(exporter.runs.single.passphrase, 'a long passphrase');
      expect(
        find.textContaining('cannot be opened without the passphrase'),
        findsOneWidget,
      );
    });

    testWidgets('leaving the passphrase screen keeps protection off', (
      tester,
    ) async {
      await openSettings(tester);
      await tapText(tester, 'Export');
      await tapText(tester, 'Protect with a passphrase');
      await tester.pageBack();
      await tester.pumpAndSettle();
      final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(toggle.value, isFalse);
      await tapText(tester, 'Make file');
      expect(exporter.runs.single.passphrase, isNull);
    });
  });
}
