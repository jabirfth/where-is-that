import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/database.dart';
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
