import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/app.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/providers.dart';
import 'package:whereisthat/sync/apart.dart';

import 'crypto.dart';
import 'fake_account.dart';
import 'fakes.dart';
import 'test_database.dart';

/// Everything a widget test may want to look at or steer.
class TestApp {
  TestApp({AppDatabase? database}) : database = database ?? testDatabase();

  final AppDatabase database;
  final photos = MemoryPhotoStore();
  final source = FakePhotoSource();
  final clock = TickingClock();
  final account = FakeAccount();
  final device = FakeDevice();
  final compressor = FakeCompressor();
  final vault = FakeKeyVault();

  /// The app's cache folder; widget tests never write to it.
  final cache = Directory('${Directory.systemTemp.path}/wit_widget_cache');

  /// Files sent to another app, and files saved to the phone by name.
  final sharedFiles = <File>[];
  final savedFiles = <String>[];

  /// What the file picker returns next; null as if cancelled.
  File? pickedFile;
  int pickCalls = 0;

  /// Texts sent to another app.
  final shared = <String>[];

  List<Override> get overrides => [
    databaseProvider.overrideWithValue(database),
    photoStoreProvider.overrideWithValue(photos),
    photoSourceProvider.overrideWithValue(source),
    clockProvider.overrideWithValue(clock.call),
    accountProvider.overrideWithValue(account),
    deviceProvider.overrideWithValue(device),
    photoCompressorProvider.overrideWithValue(compressor),
    keyVaultProvider.overrideWithValue(vault),
    kdfProvider.overrideWithValue(const FastKdf()),
    shareTextProvider.overrideWithValue((text) async => shared.add(text)),
    cacheDirectoryProvider.overrideWithValue(cache),
    shareFileProvider.overrideWithValue((file) async => sharedFiles.add(file)),
    saveFileProvider.overrideWithValue((name, data) async {
      savedFiles.add(name);
      return true;
    }),
    pickFileProvider.overrideWithValue(() async {
      pickCalls++;
      return pickedFile;
    }),
    ...extraOverrides,
  ];

  /// Added after the others, such as a fake exporter.
  final extraOverrides = <Override>[];
}

/// Pumps the whole app with an in-memory database and fakes.
Future<TestApp> pumpApp(WidgetTester tester, {TestApp? app}) async {
  // The fake clock of widget tests never lets another isolate answer.
  runApart = runInPlace;
  addTearDown(() => runApart = Isolate.run);
  final testApp = app ?? TestApp();
  await tester.pumpWidget(
    ProviderScope(overrides: testApp.overrides, child: const WhereIsThatApp()),
  );
  await tester.pumpAndSettle();
  addTearDown(testApp.database.close);
  return testApp;
}
