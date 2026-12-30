import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/crypto.dart';
import '../support/fakes.dart';
import 'backup_harness.dart';

/// US6-5, FR-007: an interrupted export leaves no file in exports/.
void main() {
  late BackupPhone phone;

  setUp(() async {
    phone = BackupPhone();
    await phone.seedFast(10, placeCount: 10, withPhotos: 4);
  });
  tearDown(() => phone.close());

  Future<void> noFileLeft(Future<void> Function() run, Matcher throws) async {
    await expectLater(run(), throws);
    expect(phone.cacheFiles('exports'), isEmpty);
    final exports = Directory(p.join(phone.cache.path, 'exports'));
    if (exports.existsSync()) expect(exports.listSync(), isEmpty);
  }

  test('cancelled at every step', () async {
    for (final choice in PhotoChoice.values) {
      final plan = await phone.exporter.plan(choice);
      for (var at = 1; at < plan.photoCount * 2 + 2; at++) {
        final cancel = CancelToken();
        await noFileLeft(
          () => phone.exporter.run(
            plan,
            cancel: cancel,
            progress: (done, _) {
              if (done == at) cancel.cancel();
            },
          ),
          throwsA(isA<ExportCancelled>()),
        );
      }
    }
  });

  test('failing on each photo, as a full disk would', () async {
    final plan = await phone.exporter.plan(PhotoChoice.compressed);
    for (var n = 0; n < plan.photoCount; n++) {
      final failing = _FailingCompressor(failOn: n);
      final exporter = Exporter(
        phone.state,
        phone.photos,
        failing,
        phone.device,
        phone.cache,
        kdf: const FastKdf(),
      );
      await noFileLeft(
        () => exporter.run(plan),
        throwsA(isA<FileSystemException>()),
      );
    }
  });

  test('out of space before it starts, in either choice', () async {
    for (final choice in PhotoChoice.values) {
      final plan = await phone.exporter.plan(choice);
      phone.device.free = plan.neededBytes - 1;
      await noFileLeft(
        () => phone.exporter.run(plan),
        throwsA(isA<NotEnoughSpace>()),
      );
    }
  });

  test('a stale partial file is removed at start-up', () async {
    final exports = Directory(p.join(phone.cache.path, 'exports'))
      ..createSync(recursive: true);
    File(p.join(exports.path, '.partial-1234')).writeAsStringSync('half');
    File(p.join(exports.path, '.partial-1234.photos', 'ph.jpg'))
      ..createSync(recursive: true)
      ..writeAsStringSync('staged');
    await phone.items.cleanUp(cache: phone.cache);
    expect(exports.listSync(), isEmpty);
  });
}

/// Compresses like [FakeCompressor], but fails on the [failOn]th photo
/// (from 0) with a disk error.
class _FailingCompressor implements PhotoCompressor {
  _FailingCompressor({required this.failOn});

  final int failOn;
  final _inner = FakeCompressor();
  var _calls = 0;

  @override
  Future<CompressedPhoto> compress(File original) async {
    if (_calls++ == failOn) {
      throw const FileSystemException('No space left on device');
    }
    return _inner.compress(original);
  }
}
