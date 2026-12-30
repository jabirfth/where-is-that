import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../test/backup/backup_harness.dart';
import '../test/support/crypto.dart';
import 'photo_compress_test.dart' show cameraLikeJpeg;

/// Export and import times on a phone (specs/007-export-import-release,
/// SC-004), with the real photo compressor:
///   bash tool/integration_tests.sh
///
/// On the owner's phone, 1,000 items with 200 photos: export under 1 minute
/// with the photos as kept, under 4 minutes compressed, and each import
/// under 2 minutes. An emulator's speed says nothing about a phone's, so
/// with `--dart-define=EMULATOR=true` the runs only have to end.
const onEmulator = bool.fromEnvironment('EMULATOR');

const items = 1000;
const photos = 200;

/// Photos as a 12 MP camera takes them: a few distinct shots, reused.
const shots = 4;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'export 1,000 items with 200 photos, both ways, and import them',
    (tester) async {
      final from = BackupPhone();
      final to = BackupPhone();
      addTearDown(() => tester.runAsync(from.close));
      addTearDown(() => tester.runAsync(to.close));

      await tester.runAsync(() => seed(tester, from));
      final exporter = Exporter(
        from.state,
        from.photos,
        const NativePhotoCompressor(),
        from.device,
        from.cache,
        kdf: const FastKdf(),
      );

      final files = <PhotoChoice, File>{};
      for (final (choice, name, limit) in [
        (PhotoChoice.original, 'original', const Duration(minutes: 1)),
        (PhotoChoice.compressed, 'compressed', const Duration(minutes: 4)),
      ]) {
        final watch = Stopwatch()..start();
        final file = await tester.runAsync(
          () async => exporter.run(await exporter.plan(choice)),
        );
        watch.stop();
        files[choice] = file!;
        // ignore: avoid_print
        print(
          'Export $name: ${watch.elapsedMilliseconds} ms, '
          '${file.lengthSync()} bytes',
        );
        if (!onEmulator) expect(watch.elapsed, lessThan(limit));
      }

      for (final (choice, name) in [
        (PhotoChoice.original, 'original'),
        (PhotoChoice.compressed, 'compressed'),
      ]) {
        final watch = Stopwatch()..start();
        final result = await tester.runAsync(() async {
          final plan = await to.importer.read(files[choice]!);
          return to.importer.apply(plan);
        });
        watch.stop();
        // ignore: avoid_print
        print('Import $name: ${watch.elapsedMilliseconds} ms');
        if (!onEmulator) {
          expect(watch.elapsed, lessThan(const Duration(minutes: 2)));
        }
        if (choice == PhotoChoice.original) {
          expect(result!.added, items + 100, reason: 'items and places');
        }
      }

      final shown = await tester.runAsync(
        () => to.db.select(to.db.items).get(),
      );
      expect(shown, hasLength(items));
      expect(shown!.where((row) => row.photoFile != null), hasLength(photos));
    },
    timeout: const Timeout(Duration(minutes: 30)),
  );
}

/// 1,000 items under 100 places, the first 200 with a camera-like photo.
Future<void> seed(WidgetTester tester, BackupPhone phone) async {
  final ids = await phone.seedFast(items);
  final bytes = <Uint8List>[
    for (var i = 0; i < shots; i++) await cameraLikeJpeg(4000, 3000),
  ];
  for (var i = 0; i < photos; i++) {
    final photoId = 'photo$i';
    final name = await phone.photos.saveCopy(photoId, bytes[i % shots]);
    await (phone.db.update(
      phone.db.items,
    )..where((t) => t.id.equals(ids[i]))).write(
      ItemsCompanion(
        photoId: Value(photoId),
        photoFile: Value(name),
        photoIsCopy: const Value(false),
      ),
    );
  }
}
