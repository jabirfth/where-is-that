import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/item_repository.dart';
import 'data/photo_store.dart';
import 'data/providers.dart';
import 'data/stamp_clock.dart';
import 'data/thumbnailer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = AppDatabase.open();
  final photoStore = FilePhotoStore(
    await getApplicationSupportDirectory(),
    const JpegThumbnailer(),
  );
  // Change stamps must stay past every stamp already stored.
  final cache = await getTemporaryDirectory();
  final stamps = StampClock(DateTime.now);
  await stamps.seedFrom(database);
  // Finishes deletes whose undo time ended with the app, removes orphan
  // photos, and tidies export and import files in the cache. A failure
  // here must not stop the app from opening.
  try {
    await ItemRepository(
      database,
      photoStore,
      stamps: stamps,
    ).cleanUp(cache: cache);
  } on Exception catch (error) {
    debugPrint('Clean-up failed: $error');
  }

  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(database),
      photoStoreProvider.overrideWithValue(photoStore),
      stampClockProvider.overrideWithValue(stamps),
      cacheDirectoryProvider.overrideWithValue(cache),
    ],
  );
  // Reads the sync state and signs in again silently, then syncs; never
  // throws, and the app opens without waiting for it.
  final engine = container.read(syncEngineProvider);
  final scheduler = container.read(syncSchedulerProvider)..attach(database);
  unawaited(engine.started.then((_) => scheduler.onStart()));

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const WhereIsThatApp(),
    ),
  );
}
