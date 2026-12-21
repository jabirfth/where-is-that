import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/item_repository.dart';
import 'data/photo_store.dart';
import 'data/providers.dart';
import 'data/thumbnailer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = AppDatabase.open();
  final photoStore = FilePhotoStore(
    await getApplicationSupportDirectory(),
    const JpegThumbnailer(),
  );
  // Finishes deletes whose undo time ended with the app, removes orphan
  // photos. A failure here must not stop the app from opening.
  try {
    await ItemRepository(database, photoStore, now: DateTime.now).cleanUp();
  } on Exception catch (error) {
    debugPrint('Clean-up failed: $error');
  }

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        photoStoreProvider.overrideWithValue(photoStore),
      ],
      child: const WhereIsThatApp(),
    ),
  );
}
