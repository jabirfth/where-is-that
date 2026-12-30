import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/kdf.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/sync/sync_state.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/fake_backup.dart';
import '../support/pump_app.dart';

/// User Stories 2, 3 and 6 of specs/007-export-import-release/spec.md.
void main() {
  late FakeImporter importer;

  Future<TestApp> openSettings(WidgetTester tester) async {
    final app = TestApp();
    importer = FakeImporter();
    app.pickedFile = File('/memory/cache/file_picker/export.wit');
    app.extraOverrides.add(importerProvider.overrideWithValue(importer));
    await pumpApp(tester, app: app);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Import'), 300);
    return app;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('SC-005: Settings, Import, [pick], Import: 2 taps', (
    tester,
  ) async {
    final app = await openSettings(tester);
    await tapText(tester, 'Import'); // 1, then the picker.
    expect(app.pickCalls, 1);
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Import')); // 2
    await tester.pumpAndSettle();
    expect(importer.applies, 1);
    expect(find.text('Import finished: 7 added, 0 changed.'), findsOneWidget);
  });

  testWidgets('a cancelled picker opens nothing', (tester) async {
    final app = await openSettings(tester);
    app.pickedFile = null;
    await tapText(tester, 'Import');
    expect(find.text('The file holds:'), findsNothing);
  });

  testWidgets('US2-2: the date and contents show before anything changes', (
    tester,
  ) async {
    await openSettings(tester);
    await tapText(tester, 'Import');
    expect(find.textContaining(RegExp(r'Made on .*2026')), findsOneWidget);
    expect(find.text('The file holds:'), findsOneWidget);
    expect(find.textContaining('5 items'), findsOneWidget);
    expect(find.textContaining('2 places'), findsOneWidget);
    expect(find.textContaining('3 photos'), findsOneWidget);
    expect(find.textContaining('Photos compressed'), findsOneWidget);
    expect(importer.applies, 0);
  });

  testWidgets('US2-3: the merge note shows only on a phone with data', (
    tester,
  ) async {
    await openSettings(tester);
    await tapText(tester, 'Import');
    expect(find.textContaining('most recent change'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    importer
      ..phoneHasData = true
      ..onBoth = 4;
    await tapText(tester, 'Import');
    expect(
      find.textContaining(
        '4 items or places are both on this phone and in the file',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Nothing on this phone is deleted'),
      findsOneWidget,
    );
  });

  testWidgets('after the result, search shows the new items', (tester) async {
    final app = await openSettings(tester);
    importer.onApply = () async {
      await SyncState(
        app.database,
        StampClock(app.clock.call),
      ).apply(fakeRecords(items: 2));
    };
    await tapText(tester, 'Import');
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'imported');
    await tester.pumpAndSettle();
    expect(find.text('Imported 0'), findsOneWidget);
    expect(find.text('Imported 1'), findsOneWidget);
  });

  testWidgets('progress is shown while the import runs', (tester) async {
    await openSettings(tester);
    importer.hold = Completer<void>();
    await tapText(tester, 'Import');
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pump();
    expect(find.text('Importing: 33%'), findsOneWidget);
    importer.hold!.complete();
    await tester.pumpAndSettle();
  });

  group('each Validation case shows its message and changes nothing', () {
    for (final (error, message) in [
      (const NotAnExport(), 'This is not a Where Is That export.'),
      (const NewerExport(2), 'Update the app to import it.'),
      (const DamagedExport('cut'), 'This file is damaged or incomplete.'),
    ]) {
      testWidgets('$error when read', (tester) async {
        final app = await openSettings(tester);
        await ItemRepository(
          app.database,
          app.photos,
          now: app.clock.call,
        ).record(const PickedPhoto('/a.jpg'));
        importer.readFailure = error;
        await tapText(tester, 'Import');
        expect(find.textContaining(message), findsOneWidget);
        expect(find.textContaining('Nothing was changed'), findsOneWidget);
        expect(importer.applies, 0);
        expect(find.text('Choose another file'), findsOneWidget);
      });
    }

    testWidgets('damage found while importing', (tester) async {
      await openSettings(tester);
      importer.applyFailure = const DamagedExport('photo');
      await tapText(tester, 'Import');
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();
      expect(
        find.text('This file is damaged or incomplete. Nothing was changed.'),
        findsOneWidget,
      );
    });

    testWidgets('no space', (tester) async {
      await openSettings(tester);
      importer.applyFailure = const NotEnoughSpace(needed: 200 << 20, free: 0);
      await tapText(tester, 'Import');
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();
      expect(find.textContaining('about 200 MB free space'), findsOneWidget);
    });
  });

  testWidgets('leaving before Import discards the picked copy', (tester) async {
    final app = await openSettings(tester);
    await tapText(tester, 'Import');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(importer.discarded.single.path, app.pickedFile!.path);
  });

  group('US3: a protected file', () {
    Future<void> openProtected(WidgetTester tester) async {
      await openSettings(tester);
      importer
        ..passphrase = 'the right passphrase'
        ..header = ExportHeader(
          format: 1,
          madeAt: importer.header.madeAt,
          appVersion: exportAppVersion,
          photos: PhotoChoice.original,
          protection: ExportProtection(
            kdf: Argon2Params.standard,
            salt: Uint8List(16),
            keyId: KeyId(Uint8List(16)),
            check: Uint8List(48),
          ),
        );
      await tapText(tester, 'Import');
    }

    testWidgets('asks for the passphrase before the contents', (tester) async {
      await openProtected(tester);
      expect(find.textContaining('Made on'), findsOneWidget);
      expect(
        find.text('This file is protected by a passphrase.'),
        findsOneWidget,
      );
      expect(find.text('The file holds:'), findsNothing);
      await tester.enterText(find.byType(TextField), 'the right passphrase');
      await tapText(tester, 'Open');
      expect(importer.reads.last, 'the right passphrase');
      expect(find.text('The file holds:'), findsOneWidget);
      expect(find.textContaining('Photos as kept'), findsOneWidget);
    });

    testWidgets('a wrong one shows the message and changes nothing', (
      tester,
    ) async {
      await openProtected(tester);
      await tester.enterText(find.byType(TextField), 'not this one at all');
      await tapText(tester, 'Open');
      expect(
        find.text(
          'This passphrase does not open this file. Nothing was changed.',
        ),
        findsOneWidget,
      );
      expect(find.text('The file holds:'), findsNothing);
      expect(importer.applies, 0);
      // The owner can try again.
      await tester.enterText(find.byType(TextField), 'the right passphrase');
      await tapText(tester, 'Open');
      expect(find.text('The file holds:'), findsOneWidget);
    });
  });
}
