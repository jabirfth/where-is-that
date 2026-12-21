import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:whereisthat/app.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/providers.dart';

import 'fakes.dart';
import 'test_database.dart';

/// Everything a widget test may want to look at or steer.
class TestApp {
  TestApp({AppDatabase? database}) : database = database ?? testDatabase();

  final AppDatabase database;
  final photos = MemoryPhotoStore();
  final source = FakePhotoSource();
  final clock = TickingClock();

  List<Override> get overrides => [
    databaseProvider.overrideWithValue(database),
    photoStoreProvider.overrideWithValue(photos),
    photoSourceProvider.overrideWithValue(source),
    clockProvider.overrideWithValue(clock.call),
  ];
}

/// Pumps the whole app with an in-memory database and fakes.
Future<TestApp> pumpApp(WidgetTester tester, {TestApp? app}) async {
  final testApp = app ?? TestApp();
  await tester.pumpWidget(
    ProviderScope(overrides: testApp.overrides, child: const WhereIsThatApp()),
  );
  await tester.pumpAndSettle();
  addTearDown(() async {
    // Unmount first so drift's stream queries are cancelled, then close.
    await tester.pumpWidget(const SizedBox());
    await testApp.database.close();
  });
  return testApp;
}
