import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';

import '../support/fakes.dart';
import '../support/test_database.dart';

/// specs/007-export-import-release/data-model.md, Jobs.exportCleanup and
/// Jobs.importStaging.
void main() {
  late AppDatabase db;
  late Directory cache;
  late DateTime now;
  late ItemRepository items;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    cache = Directory.systemTemp.createTempSync('cache_');
    addTearDown(() => cache.deleteSync(recursive: true));
    now = DateTime(2026, 12, 30, 12);
    items = ItemRepository(db, MemoryPhotoStore(), now: () => now);
  });

  File file(String path, {Duration age = Duration.zero}) {
    final f = File(p.join(cache.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    f.setLastModifiedSync(now.subtract(age));
    return f;
  }

  List<String> left() =>
      cache
          .listSync(recursive: true)
          .whereType<File>()
          .map(
            (f) => p.relative(f.path, from: cache.path).replaceAll(r'\', '/'),
          )
          .toList()
        ..sort();

  test('exports older than a day go, recent ones stay', () async {
    file('exports/where-is-that-2026-12-28.wit', age: const Duration(days: 2));
    file('exports/where-is-that-2026-12-30.wit', age: const Duration(hours: 2));
    await items.cleanUp(cache: cache);
    expect(left(), ['exports/where-is-that-2026-12-30.wit']);
  });

  test(
    'a partial export goes whatever its age, with its staged photos',
    () async {
      file('exports/.partial-1234', age: const Duration(minutes: 1));
      file('exports/.partial-1234.photos/ph1.jpg');
      await items.cleanUp(cache: cache);
      expect(left(), isEmpty);
      expect(Directory(p.join(cache.path, 'exports')).listSync(), isEmpty);
    },
  );

  test('everything staged for an import goes', () async {
    file('imports/ph1.tmp');
    file('imports/ph2.tmp', age: const Duration(days: 3));
    await items.cleanUp(cache: cache);
    expect(left(), isEmpty);
  });

  test('copies made by the file picker go', () async {
    file('file_picker/1767000000/where-is-that-2026-12-30.wit');
    file('other/keep.txt');
    await items.cleanUp(cache: cache);
    expect(left(), ['other/keep.txt']);
  });

  test('a missing cache folder is not an error', () async {
    cache.deleteSync(recursive: true);
    await items.cleanUp(cache: cache);
    cache.createSync();
  });
}
