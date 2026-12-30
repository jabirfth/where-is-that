import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';

import 'backup_harness.dart';

/// SC-001, SC-002, FR-009, FR-010: export on A, import on an empty B.
void main() {
  late BackupPhone a;
  late BackupPhone b;

  setUp(() {
    a = BackupPhone();
    b = BackupPhone(start: DateTime.utc(2027, 1, 5));
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  for (final choice in PhotoChoice.values) {
    test('1,000 items, 100 places and 200 photos, ${choice.name}', () async {
      final ids = await a.seedFast(1000, placeCount: 100, withPhotos: 200);
      // Some history too: a deleted and a renamed item, a removed place.
      await a.items.delete(ids[500]);
      await a.items.rename(ids[501], 'Renamed on A');
      final old = await a.places.findOrCreate('Old shelf');
      await a.places.remove(old.id);

      final file = await a.exporter.run(await a.exporter.plan(choice));
      final plan = await b.importer.read(file);
      expect(plan.items, 999);
      expect(plan.places, 100);
      expect(plan.photos, 200);
      expect(plan.phoneHasData, isFalse);
      final result = await b.importer.apply(plan);
      expect(result.added, 1099);

      // Record for record, apart from device and writtenAt.
      final fromA = await a.records();
      final onB = await b.records();
      expect(onB.places, fromA.places);
      expect(onB.items, fromA.items);

      // Every photo is there: as kept, or the compressed bytes.
      final photosA = await a.photoBytesByItem();
      final photosB = await b.photoBytesByItem();
      expect(photosB.keys.toSet(), photosA.keys.toSet());
      expect(photosB, hasLength(200));
      for (final MapEntry(key: id, value: bytesA) in photosA.entries) {
        final expected = choice == PhotoChoice.original
            ? bytesA
            : (await a.compressor.compress(
                a.photos.photo(
                  (await a.state.livePhotos())
                      .firstWhere(
                        (p) => p.photoId == 'a-photo${ids.indexOf(id)}',
                      )
                      .photoFile!,
                ),
              )).bytes;
        expect(
          sha256.convert(photosB[id]!),
          sha256.convert(expected),
          reason: id,
        );
      }

      // Search finds 10 known names.
      for (final n in [0, 1, 99, 100, 250, 499, 501, 777, 998, 999]) {
        final name = n == 501 ? 'Renamed on A' : 'Item a $n';
        final found = await b.items.watchSearch(name).first;
        expect(found.map((v) => v.name), contains(name), reason: name);
      }
      expect(await b.items.watchSearch('Item a 500').first, isEmpty);

      // A second import changes no row and adds no file (SC-002, FR-010).
      final second = await a.exporter.run(await a.exporter.plan(choice));
      final rows = await b.db.select(b.db.items).get();
      final placeRows = await b.db.select(b.db.places).get();
      final files = b.photoFiles();
      final again = await b.importer.apply(await b.importer.read(second));
      expect(again.added, 0);
      expect(again.changed, 0);
      expect(await b.db.select(b.db.items).get(), rows);
      expect(await b.db.select(b.db.places).get(), placeRows);
      expect(b.photoFiles(), files);
    });
  }
}
