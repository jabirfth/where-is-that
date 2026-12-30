import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/data/photo_store.dart';

import '../support/fakes.dart';

void main() {
  late Directory root;
  late Directory camera;
  late CopyThumbnailer thumbnailer;
  late FilePhotoStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('photo_store_');
    camera = Directory.systemTemp.createTempSync('camera_');
    thumbnailer = CopyThumbnailer();
    store = FilePhotoStore(root, thumbnailer);
  });

  tearDown(() {
    root.deleteSync(recursive: true);
    camera.deleteSync(recursive: true);
  });

  File cameraFile(String name, List<int> bytes) =>
      File(p.join(camera.path, name))..writeAsBytesSync(bytes);

  List<String> filesUnder(Directory dir) =>
      dir
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => p.relative(f.path, from: dir.path).replaceAll(r'\', '/'))
          .toList()
        ..sort();

  test('copies the bytes unchanged and keeps the extension', () async {
    final bytes = List<int>.generate(5000, (i) => i % 256);
    final source = cameraFile('IMG_1.HEIC', bytes);

    final name = await store.save(source.path);

    expect(name, endsWith('.heic'));
    expect(store.photo(name).readAsBytesSync(), bytes);
    expect(store.thumbnail(name).existsSync(), isTrue);
    expect(store.thumbnail(name).path, endsWith('.jpg'));
    expect(source.readAsBytesSync(), bytes, reason: 'source left unchanged');
  });

  test('uses jpg when the source has no extension', () async {
    final name = await store.save(cameraFile('picked', [1, 2, 3]).path);
    expect(name, endsWith('.jpg'));
  });

  test('gives every photo its own name', () async {
    final a = await store.save(cameraFile('a.jpg', [1]).path);
    final b = await store.save(cameraFile('b.jpg', [2]).path);
    expect(a, isNot(b));
  });

  test('leaves only the final files after success', () async {
    final name = await store.save(cameraFile('a.jpg', [1]).path);
    final id = p.basenameWithoutExtension(name);
    expect(filesUnder(root), ['photos/$name', 'thumbs/$id.jpg']);
  });

  test('leaves nothing when the thumbnail fails', () async {
    thumbnailer.fail = true;
    await expectLater(
      store.save(cameraFile('a.jpg', [1, 2]).path),
      throwsA(isA<RecordFailure>()),
    );
    expect(filesUnder(root), isEmpty);
  });

  test('leaves nothing when the source cannot be read', () async {
    await expectLater(
      store.save(p.join(camera.path, 'missing.jpg')),
      throwsA(isA<RecordFailure>()),
    );
    expect(filesUnder(root), isEmpty);
  });

  test('removes a photo and its thumbnail', () async {
    final name = await store.save(cameraFile('a.jpg', [1]).path);
    await store.remove(name);
    expect(filesUnder(root), isEmpty);
    await store.remove(name); // removing twice is harmless
  });

  test('removes files that belong to no item, and temporary files', () async {
    final keep = await store.save(cameraFile('a.jpg', [1]).path);
    final orphan = await store.save(cameraFile('b.png', [2]).path);
    File(p.join(root.path, 'photos', 'left.tmp')).writeAsStringSync('x');
    File(p.join(root.path, 'thumbs', 'left.tmp.jpg')).writeAsStringSync('x');

    await store.removeAllExcept({keep});

    final id = p.basenameWithoutExtension(keep);
    expect(filesUnder(root), ['photos/$keep', 'thumbs/$id.jpg']);
    expect(store.photo(orphan).existsSync(), isFalse);
  });

  test('clean-up works before any photo was saved', () async {
    await store.removeAllExcept({});
    expect(filesUnder(root), isEmpty);
  });

  group('saveCopy', () {
    test('writes the copy and its thumbnail under the photo id', () async {
      final bytes = List<int>.generate(3000, (i) => (i * 7) % 256);
      final name = await store.saveCopy('abc', bytes);
      expect(name, 'abc.jpg');
      expect(store.photo(name).readAsBytesSync(), bytes);
      expect(store.thumbnail(name).existsSync(), isTrue);
      expect(filesUnder(root), ['photos/abc.jpg', 'thumbs/abc.jpg']);
    });

    test('leaves no file when the thumbnail fails', () async {
      thumbnailer.fail = true;
      await expectLater(
        store.saveCopy('abc', [1, 2, 3]),
        throwsA(isA<RecordFailure>()),
      );
      expect(filesUnder(root), isEmpty);
    });
  });

  group('saveImported', () {
    test('moves the checked file into the store, with a thumbnail', () async {
      final bytes = List<int>.generate(3000, (i) => i % 251);
      final staged = cameraFile('ph7.tmp', bytes);

      final name = await store.saveImported('ph7', staged, '.png');

      expect(name, 'ph7.png');
      expect(store.photo(name).readAsBytesSync(), bytes);
      expect(store.thumbnail(name).existsSync(), isTrue);
      expect(staged.existsSync(), isFalse, reason: 'moved, not copied');
      expect(filesUnder(root), ['photos/ph7.png', 'thumbs/ph7.jpg']);
    });

    test('on error no file is left and RecordFailure is thrown', () async {
      thumbnailer.fail = true;
      final staged = cameraFile('ph8.tmp', [1, 2, 3]);
      await expectLater(
        store.saveImported('ph8', staged, '.jpg'),
        throwsA(isA<RecordFailure>()),
      );
      expect(filesUnder(root), isEmpty);
      expect(staged.existsSync(), isFalse);
    });

    test('a missing staged file is a RecordFailure', () async {
      await expectLater(
        store.saveImported('ph9', File(p.join(camera.path, 'gone')), '.jpg'),
        throwsA(isA<RecordFailure>()),
      );
      expect(filesUnder(root), isEmpty);
    });
  });
}
