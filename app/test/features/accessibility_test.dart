import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/app.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/photo_source.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/fake_store.dart';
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
    final box = await places.findOrCreate('Attic, box 3');
    await items.move(id, box.id);
    await places.findOrCreate('Top shelf', parentId: box.id);
    // The backup offer has its own checks in backup_offer_test.dart.
    await LocalSettingsStore(app.database).setOfferDismissed();
    return app;
  }

  /// Every screen and mode the owner can reach.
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
    'place sheet inside a place': (tester) async {
      await tester.tap(find.text('Christmas decorations for the tree'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attic, box 3'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open Attic, box 3'));
      await tester.pumpAndSettle();
    },
    'Places screen': (tester) async {
      await tester.tap(find.byTooltip('Places'));
      await tester.pumpAndSettle();
    },
    'place contents': (tester) async {
      await tester.tap(find.byTooltip('Places'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attic, box 3'));
      await tester.pumpAndSettle();
    },
    'selection mode': (tester) async {
      await tester.longPress(find.text('Christmas decorations for the tree'));
      await tester.pumpAndSettle();
    },
  };

  Future<void> connected(TestApp app, [SyncProblem? problem]) async {
    final settings = LocalSettingsStore(app.database);
    await settings.setAccount('owner@example.com');
    await settings.setLastSyncAt(app.clock().millisecondsSinceEpoch);
    if (problem != null) await settings.setProblem(problem);
    app.account.signedIn = true;
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
  }

  Future<void> photoBackupOn(TestApp app) async {
    await connected(app);
    await SharedSettingsStore(
      app.database,
      StampClock(app.clock.call),
    ).setPhotoBackup(true);
  }

  Future<void> tapPhotoSwitch(WidgetTester tester) async {
    await openSettings(tester);
    final photoSwitch = find.widgetWithText(SwitchListTile, 'Back up photos');
    // On a small screen with large text the list builds it only on scroll.
    await tester.scrollUntilVisible(
      photoSwitch,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(photoSwitch);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
  }

  /// Connected with photo backup off, the items' photos only in Drive: a
  /// reinstalled app (FR-022).
  Future<void> photosInDrive(TestApp app) async {
    await connected(app);
    for (final row in await app.database.select(app.database.items).get()) {
      app.account.cloud.photos[row.photoId!] = StoredPhoto(
        Uint8List.fromList(List.filled(1024, 1)),
        'unused',
        DateTime.utc(2026, 12, 20),
      );
    }
    await app.database
        .update(app.database.items)
        .write(const ItemsCompanion(photoFile: Value(null)));
  }

  /// A photo pass, as after a sync.
  Future<void> photoPass(WidgetTester tester) async {
    await ProviderScope.containerOf(tester.element(find.byType(WhereIsThatApp)))
        .read(photoSyncProvider)
        .run();
    await tester.pumpAndSettle();
  }

  /// Cloud backup: each screen with the state it needs.
  final cloudScreens =
      <
        String,
        (Future<void> Function(TestApp), Future<void> Function(WidgetTester))
      >{
        'backup offer': (
          (app) async {
            await (app.database.delete(
              app.database.localSettings,
            )..where((t) => t.key.equals('offerDismissed'))).go();
          },
          (tester) async {},
        ),
        'sync notice': (
          (app) => connected(app, SyncProblem.driveFull),
          (tester) async {},
        ),
        'Settings, not connected': ((app) async {}, openSettings),
        'Settings, connected': (connected, openSettings),
        'Settings with a problem': (
          (app) => connected(app, SyncProblem.signInNeeded),
          openSettings,
        ),
        'disconnect dialog': (
          connected,
          (tester) async {
            await openSettings(tester);
            await tester.ensureVisible(find.text('Disconnect'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Disconnect'));
            await tester.pumpAndSettle();
          },
        ),
        'Settings, photo backup on': (photoBackupOn, openSettings),
        'photo backup confirmation': (
          connected,
          (tester) => tapPhotoSwitch(tester),
        ),
        'stop photo backup confirmation': (
          photoBackupOn,
          (tester) => tapPhotoSwitch(tester),
        ),
        'photo download offer': (
          photosInDrive,
          (tester) async {
            await photoPass(tester);
            expect(find.text('Photos in Google Drive'), findsOneWidget);
          },
        ),
        'Settings, downloading photos': (
          (app) async {
            await photosInDrive(app);
            app.device.unmetered = false;
            await LocalSettingsStore(app.database)
                .setPhotoOffer(PhotoOfferAnswer.accepted);
          },
          (tester) async {
            await photoPass(tester);
            await openSettings(tester);
            // On a small screen with large text the list builds it only on
            // scroll.
            await tester.scrollUntilVisible(
              find.widgetWithText(SwitchListTile, 'Wi-Fi only'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            expect(find.textContaining('Downloading the photos'), findsWidgets);
          },
        ),
        'item from another phone': (
          addRemoteItem,
          (tester) async {
            await tester.tap(find.text('Ladder'));
            await tester.pumpAndSettle();
          },
        ),
      };

  final all = {
    for (final MapEntry(key: screen, value: open) in screens.entries)
      screen: ((TestApp app) async {}, open),
    ...cloudScreens,
  };

  for (final MapEntry(key: screen, value: (prepare, open)) in all.entries) {
    Future<TestApp> appFor() async {
      final app = await sampleApp();
      await prepare(app);
      return app;
    }

    for (final brightness in Brightness.values) {
      testWidgets('$screen: readable in the ${brightness.name} theme', (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await pumpApp(tester, app: await appFor());
        await open(tester);

        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    testWidgets('$screen: buttons are labelled and large enough', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, app: await appFor());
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
      await pumpApp(tester, app: await appFor());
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

  testWidgets('a missing photo is described', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await sampleApp();
    await addRemoteItem(app);
    await pumpApp(tester, app: app);
    expect(find.bySemanticsLabel(RegExp('Ladder')), findsWidgets);
    await tester.tap(find.text('Ladder'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('No photo of Ladder')), findsWidgets);
    semantics.dispose();
  });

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

  testWidgets('an item row reads its name and its path in order', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = await sampleApp();
    final items = ItemRepository(app.database, app.photos, now: app.clock.call);
    // A plain query: streams wait on timers that a widget test holds back.
    final shelf = await (app.database.select(
      app.database.places,
    )..where((t) => t.name.equals('Top shelf'))).getSingle();
    final id = await items.record(const PickedPhoto('/c.jpg'));
    await items.rename(id, 'Lamp');
    await items.move(id, shelf.id);
    await pumpApp(tester, app: app);

    expect(
      tester.getSemantics(find.widgetWithText(ListTile, 'Lamp')),
      isSemantics(label: 'Lamp\nAttic, box 3, Top shelf'),
    );
    semantics.dispose();
  });
}

/// "Ladder", recorded on another phone: its photo is not on this one.
Future<void> addRemoteItem(TestApp app) => app.database
    .into(app.database.items)
    .insert(
      ItemsCompanion.insert(
        id: 'remote',
        name: const Value('Ladder'),
        nameKey: const Value('ladder'),
        photoId: const Value('elsewhere'),
        createdAt: 1,
        updatedAt: 1 << 45,
        nameAt: 1,
        placeAt: 1,
        deletedChangedAt: 1,
      ),
    );
