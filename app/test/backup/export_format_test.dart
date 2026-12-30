import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/snapshot.dart';

import '../support/jpeg.dart';
import 'export_fixtures.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('export_format_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Object?> readAll(File file) async {
    await readExport(file);
    return null;
  }

  Matcher throwsDamaged = throwsA(isA<DamagedExport>());

  group('round trip', () {
    test('header, data and photos come back as written', () async {
      final file = await writeExport(dir);
      final (reader, data, photos) = await readExport(file);

      final header = reader.header;
      expect(header.format, 1); // Header.format
      expect(header.madeAt, plainHeader().madeAt); // Header.madeAt
      expect(header.appVersion, exportAppVersion); // Header.appVersion
      expect(header.photos, PhotoChoice.compressed); // Header.photos
      expect(header.protection, isNull); // Header.protection
      expect(header.isProtected, isFalse);

      expect(data.records.places, sampleRecords.places); // DataEntry.places
      expect(data.records.items, sampleRecords.items); // DataEntry.items
      expect(data.records.items['i3']!.isPurged, isTrue);
      expect(data.photos, sampleData().photos); // DataEntry.photos
      expect(data.missingPhotos, 1); // DataEntry.missingPhotos
      expect(photos.map((p) => p.$1), ['ph1', 'ph3', 'ph4']); // PhotoEntry.id
      for (var i = 0; i < photos.length; i++) {
        expect(photos[i].$2, samplePhotos[i].$2);
      }
    });

    test('the layout follows data-model.md', () async {
      final file = await writeExport(dir);
      final bytes = file.readAsBytesSync();
      expect(ascii.decode(bytes.sublist(0, 4)), 'WITX'); // Layout.magic
      expect(bytes[4], 1); // Layout.format
      final offsets = entryOffsets(bytes);
      // magic, format, header length, header, data, 3 photos, end, length.
      expect(offsets, hasLength(10));
      final kinds = [for (final at in offsets.sublist(4, 9)) bytes[at]];
      expect(kinds, [1, 2, 2, 2, 3]); // Layout.entry

      // The header is gzip JSON, readable without any key.
      final headerLength = ByteData.sublistView(bytes, 5, 9).getUint32(0);
      final json = Codec.decode(
        Uint8List.sublistView(bytes, 9, 9 + headerLength),
      );
      expect(json['format'], 1);
      expect(json['photos'], 'compressed');
      expect(json['protection'], isNull);
      expect(json.keys, isNot(contains('items')));

      // The End entry: count of Photo entries and hash of every byte before.
      final endAt = offsets[8];
      final end = jsonDecode(
        utf8.decode(bytes.sublist(endAt + 5)),
      ) as Map<String, Object?>;
      expect(end['entries'], 3); // EndEntry.entries
      expect(end['sha256'], sha256.convert(bytes.sublist(0, endAt)).toString());
    });

    test('a file without photos', () async {
      final file = await writeExport(dir, photos: const []);
      final (_, data, photos) = await readExport(file);
      expect(data.photos, isEmpty);
      expect(photos, isEmpty);
    });

    test('photos as kept are labelled original', () async {
      final file = await writeExport(
        dir,
        header: plainHeader(photos: PhotoChoice.original),
      );
      final (reader, _, _) = await readExport(file);
      expect(reader.header.photos, PhotoChoice.original);
    });

    test('the writer refuses photos out of the listed order', () async {
      final writer = ExportWriter(File('${dir.path}/x.wit'), plainHeader());
      await writer.writeData(sampleData());
      expect(
        () => writer.writePhoto('ph3', samplePhotos[1].$2),
        throwsStateError,
      );
      await writer.abort();
      expect(File('${dir.path}/x.wit').existsSync(), isFalse);
    });

    test('the writer refuses to finish before every photo', () async {
      final writer = ExportWriter(File('${dir.path}/x.wit'), plainHeader());
      await writer.writeData(sampleData());
      await writer.writePhoto('ph1', samplePhotos[0].$2);
      expect(writer.finish, throwsStateError);
      await writer.abort();
    });
  });

  group('streaming', () {
    test('a 50 MB photo goes through', () async {
      final small = fakeJpeg(4000, 3000, bodyBytes: 0);
      final big = Uint8List(50 << 20)
        ..setAll(0, small.sublist(0, small.length - 2))
        ..setAll((50 << 20) - 2, [0xFF, 0xD9]);
      final photos = [('big', big)];
      final file = await writeExport(dir, photos: photos);
      final (_, _, read) = await readExport(file);
      expect(read.single.$2.length, big.length);
      expect(sha256.convert(read.single.$2), sha256.convert(big));
    });

    test('photos are read one at a time, only when asked for', () async {
      final file = await writeExport(dir);
      // Damage the last photo: taking the first one must not read it.
      final bytes = file.readAsBytesSync();
      final offsets = entryOffsets(bytes);
      bytes[offsets[7] + 20] ^= 0xFF;
      file.writeAsBytesSync(bytes);

      final reader = await ExportReader.open(file);
      await reader.readData();
      final first = await reader.photos().first;
      expect(first.$1, 'ph1');
      await reader.close();

      expect(() => readAll(file), throwsDamaged);
    });
  });

  group('Validation.notAnExport', () {
    for (final (name, bytes) in [
      ('a JPEG', fakeJpeg(100, 100)),
      ('a gzip file', Uint8List.fromList(gzip.encode(utf8.encode('{}')))),
      ('an empty file', Uint8List(0)),
      ('three bytes', Uint8List.fromList(ascii.encode('WIT'))),
      (
        'a sync state file',
        Codec.encode(
          const Snapshot(
            device: 'd',
            writtenAt: 1,
            places: {},
            items: {},
          ).toJson(),
        ).bytes,
      ),
    ]) {
      test(name, () async {
        final file = File('${dir.path}/file')..writeAsBytesSync(bytes);
        expect(() => ExportReader.open(file), throwsA(isA<NotAnExport>()));
      });
    }
  });

  group('Validation.newerVersion', () {
    test('Layout.format 2', () async {
      final file = await writeExport(dir);
      final bytes = file.readAsBytesSync()..[4] = 2;
      file.writeAsBytesSync(bytes);
      expect(
        () => ExportReader.open(file),
        throwsA(isA<NewerExport>().having((e) => e.format, 'format', 2)),
      );
    });

    test('Header.format 2', () async {
      final header = plainHeader().toJson()..['format'] = 2;
      final headerBytes = Codec.encode(header).bytes;
      final file = File('${dir.path}/newer.wit')
        ..writeAsBytesSync([
          ...ascii.encode('WITX'),
          1,
          ...(ByteData(
            4,
          )..setUint32(0, headerBytes.length)).buffer.asUint8List(),
          ...headerBytes,
        ]);
      expect(
        () => ExportReader.open(file),
        throwsA(isA<NewerExport>().having((e) => e.format, 'format', 2)),
      );
    });
  });

  group('Validation.damaged', () {
    late Uint8List whole;
    late List<int> offsets;

    setUp(() async {
      whole = (await writeExport(dir, name: 'whole.wit')).readAsBytesSync();
      offsets = entryOffsets(whole);
    });

    File withBytes(List<int> bytes) =>
        File('${dir.path}/damaged.wit')..writeAsBytesSync(bytes);

    test('a file cut at every entry boundary and inside each entry', () {
      final cuts = <int>{
        for (final at in offsets.skip(1)) ...[at, at + 1, at + 3],
        for (var i = 3; i < offsets.length - 1; i++)
          (offsets[i] + offsets[i + 1]) ~/ 2,
        whole.length - 1,
      }..removeWhere((cut) => cut < 4 || cut >= whole.length);
      for (final cut in cuts) {
        expect(
          () => readAll(withBytes(whole.sublist(0, cut))),
          throwsDamaged,
          reason: 'cut at $cut of ${whole.length}',
        );
      }
    });

    test('a byte flipped in each part', () {
      // The magic and the format byte are covered by their own cases.
      final positions = <int>{
        for (var i = 5; i < whole.length; i += 7) i,
        for (final at in offsets.sublist(2, offsets.length - 1)) ...[
          at,
          at + 1,
          at + 4,
          at + 6,
        ],
        whole.length - 1,
      }..removeWhere((i) => i >= whole.length);
      for (final i in positions) {
        final copy = Uint8List.fromList(whole)..[i] ^= 0x01;
        expect(
          () => readAll(withBytes(copy)),
          throwsDamaged,
          reason: 'byte $i',
        );
      }
    });

    test('an unknown entry kind', () {
      final copy = Uint8List.fromList(whole)..[offsets[5]] = 9;
      expect(() => readAll(withBytes(copy)), throwsDamaged);
    });

    test('a length past the end', () {
      final copy = Uint8List.fromList(whole);
      ByteData.sublistView(copy).setUint32(offsets[5] + 1, 0x7FFFFFFF);
      expect(() => readAll(withBytes(copy)), throwsDamaged);
    });

    test('bytes after the End entry', () {
      expect(() => readAll(withBytes([...whole, 0])), throwsDamaged);
      expect(() => readAll(withBytes([...whole, ...whole])), throwsDamaged);
    });

    test('a photo whose size differs from the list', () async {
      final data = sampleData();
      final photos = [...data.photos];
      final first = photos.first;
      photos[0] = PhotoInfo(
        id: first.id,
        size: first.size + 1,
        sha256: first.sha256,
        ext: first.ext,
      );
      final file = await _writeListing(dir, data, photos);
      expect(() => readAll(file), throwsDamaged);
    });

    test('a photo whose SHA-256 differs from the list', () async {
      final data = sampleData();
      final photos = [...data.photos];
      final first = photos.first;
      photos[0] = PhotoInfo(
        id: first.id,
        size: first.size,
        sha256: sha256.convert([1]).toString(),
        ext: first.ext,
      );
      final file = await _writeListing(dir, data, photos);
      expect(() => readAll(file), throwsDamaged);
    });

    test('a wrong EndEntry.entries or EndEntry.sha256', () {
      final endAt = offsets[8];
      final end = jsonDecode(
        utf8.decode(whole.sublist(endAt + 5)),
      ) as Map<String, Object?>;
      for (final wrong in [
        {...end, 'entries': 2},
        {...end, 'entries': 4},
        {
          ...end,
          'sha256': sha256.convert([0]).toString(),
        },
        {'entries': 3},
        <String, Object?>{},
      ]) {
        final body = utf8.encode(jsonEncode(wrong));
        final file = withBytes([
          ...whole.sublist(0, endAt),
          3,
          ...(ByteData(4)..setUint32(0, body.length)).buffer.asUint8List(),
          ...body,
        ]);
        expect(() => readAll(file), throwsDamaged, reason: '$wrong');
      }
    });

    test('a missing End entry', () {
      expect(
        () => readAll(withBytes(whole.sublist(0, offsets[8]))),
        throwsDamaged,
      );
    });

    test('a missing Data entry', () {
      expect(
        () => readAll(withBytes(whole.sublist(0, offsets[4]))),
        throwsDamaged,
      );
      // The first Photo entry where the Data entry should be.
      expect(
        () => readAll(
          withBytes([
            ...whole.sublist(0, offsets[4]),
            ...whole.sublist(offsets[5]),
          ]),
        ),
        throwsDamaged,
      );
    });

    test('a photo entry left out', () {
      expect(
        () => readAll(
          withBytes([
            ...whole.sublist(0, offsets[6]),
            ...whole.sublist(offsets[7]),
          ]),
        ),
        throwsDamaged,
      );
    });

    test('a damaged header JSON', () {
      for (final header in [
        {...plainHeader().toJson(), 'photos': 'raw'},
        {...plainHeader().toJson(), 'madeAt': 'today'},
        {...plainHeader().toJson()}..remove('appVersion'),
      ]) {
        final headerBytes = Codec.encode(header).bytes;
        final file = withBytes([
          ...ascii.encode('WITX'),
          1,
          ...(ByteData(
            4,
          )..setUint32(0, headerBytes.length)).buffer.asUint8List(),
          ...headerBytes,
          ...whole.sublist(offsets[4]),
        ]);
        expect(() => ExportReader.open(file), throwsDamaged, reason: '$header');
      }
    });
  });

  test('exportAppVersion follows pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: (\S+)\+',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(exportAppVersion, version);
  });
}

/// An export whose Data entry lists [photos] while the Photo entries hold
/// the sample photos.
Future<File> _writeListing(
  Directory dir,
  ExportData data,
  List<PhotoInfo> photos,
) async {
  final file = File('${dir.path}/listing.wit');
  final writer = ExportWriter(file, plainHeader(), checkPhotos: false);
  await writer.writeData(
    ExportData(
      records: data.records,
      photos: photos,
      missingPhotos: data.missingPhotos,
    ),
  );
  for (final (id, bytes) in samplePhotos) {
    await writer.writePhoto(id, bytes);
  }
  await writer.finish();
  return file;
}
