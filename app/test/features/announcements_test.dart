import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/providers.dart';

import '../support/fake_backup.dart';
import '../support/pump_app.dart';

/// What a screen reader says without the owner moving to it (FR-018):
/// progress, results, errors, the undo offer and sync notices.
void main() {
  /// How many live regions hold [text]: one means it is read once, when
  /// it appears or changes.
  int liveRegionsAround(WidgetTester tester, Finder text) {
    var count = 0;
    SemanticsNode? node = tester.getSemantics(text);
    while (node != null) {
      if (node.getSemanticsData().flagsCollection.isLiveRegion) count++;
      node = node.parent;
    }
    return count;
  }

  void expectAnnounced(WidgetTester tester, Finder text) {
    expect(text, findsOneWidget);
    expect(liveRegionsAround(tester, text), 1, reason: 'read once');
  }

  Future<TestApp> appWithItem() async {
    final app = TestApp();
    final id = await ItemRepository(
      app.database,
      app.photos,
      now: app.clock.call,
    ).record(const PickedPhoto('/a.jpg'));
    await ItemRepository(
      app.database,
      app.photos,
      now: app.clock.call,
    ).rename(id, 'Spare keys');
    return app;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  group('export', () {
    late FakeExporter exporter;

    Future<void> openExport(WidgetTester tester) async {
      final app = await appWithItem();
      exporter = FakeExporter();
      app.extraOverrides.add(exporterProvider.overrideWithValue(exporter));
      await pumpApp(tester, app: app);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Export');
    }

    testWidgets('progress, and the running export in Settings', (tester) async {
      final semantics = tester.ensureSemantics();
      await openExport(tester);
      exporter.hold = Completer<void>();
      await tester.tap(find.text('Make file'));
      await tester.pump();
      expectAnnounced(tester, find.text('Making the file: 25%'));

      await tester.pageBack();
      await tester.pumpAndSettle();
      expectAnnounced(tester, find.text('Export running: 25%'));
      exporter.hold!.complete();
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('the result', (tester) async {
      final semantics = tester.ensureSemantics();
      await openExport(tester);
      await tapText(tester, 'Make file');
      expectAnnounced(tester, find.textContaining('The file is ready'));
      semantics.dispose();
    });

    testWidgets('an error', (tester) async {
      final semantics = tester.ensureSemantics();
      await openExport(tester);
      exporter.failure = const NotEnoughSpace(needed: 80 << 20, free: 1);
      await tapText(tester, 'Make file');
      expectAnnounced(tester, find.textContaining('Not enough space'));
      semantics.dispose();
    });
  });

  group('import', () {
    late FakeImporter importer;

    Future<void> openImport(WidgetTester tester) async {
      final app = TestApp();
      importer = FakeImporter();
      app.pickedFile = File('/memory/cache/file_picker/export.wit');
      app.extraOverrides.add(importerProvider.overrideWithValue(importer));
      await pumpApp(tester, app: app);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Import');
    }

    Future<void> tapImport(WidgetTester tester) async {
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Import'));
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    }

    testWidgets('progress', (tester) async {
      final semantics = tester.ensureSemantics();
      importer = FakeImporter();
      await openImport(tester);
      importer.hold = Completer<void>();
      await tapImport(tester);
      await tester.pump();
      expectAnnounced(tester, find.text('Importing: 33%'));
      importer.hold!.complete();
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('the result', (tester) async {
      final semantics = tester.ensureSemantics();
      await openImport(tester);
      await tapImport(tester);
      await tester.pumpAndSettle();
      expectAnnounced(tester, find.textContaining('Import finished'));
      semantics.dispose();
    });

    testWidgets('an error found while reading', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = TestApp();
      importer = FakeImporter()..readFailure = const NotAnExport();
      app.pickedFile = File('/memory/cache/file_picker/export.wit');
      app.extraOverrides.add(importerProvider.overrideWithValue(importer));
      await pumpApp(tester, app: app);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Import');
      expectAnnounced(tester, find.textContaining('not a Where Is That'));
      semantics.dispose();
    });
  });

  testWidgets('the undo offer after a delete', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, app: await appWithItem());
    await tester.tap(find.text('Spare keys'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expectAnnounced(tester, find.text('Item deleted'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('a sync notice when it appears', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await appWithItem();
    final settings = LocalSettingsStore(app.database);
    await settings.setAccount('owner@example.com');
    app.account.signedIn = true;
    await settings.setProblem(SyncProblem.signInNeeded);
    await pumpApp(tester, app: app);
    expectAnnounced(tester, find.textContaining('sign in again'));
    semantics.dispose();
  });
}
