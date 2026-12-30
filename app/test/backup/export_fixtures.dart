import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/kdf.dart';
import 'package:whereisthat/crypto/secret.dart';
import 'package:whereisthat/sync/snapshot.dart';

import '../support/jpeg.dart';

const livePlace = PlaceRecord(
  id: 'p1',
  name: 'Garage',
  nameAt: 1,
  parent: null,
  parentAt: 1,
  deleted: false,
  deletedAt: 1,
  lastUsedAt: 2,
);
const removedPlace = PlaceRecord(
  id: 'p2',
  name: 'Old shelf',
  nameAt: 3,
  parent: 'p1',
  parentAt: 3,
  deleted: true,
  deletedAt: 4,
  lastUsedAt: 3,
);
const liveItem = ItemRecord(
  id: 'i1',
  createdAt: 5,
  photo: 'ph1',
  name: 'Drill',
  nameAt: 6,
  place: 'p1',
  placeAt: 6,
  deleted: false,
  deletedAt: 5,
);
const deletedItem = ItemRecord(
  id: 'i2',
  createdAt: 7,
  photo: 'ph2',
  name: 'Saw',
  nameAt: 7,
  place: 'p1',
  placeAt: 7,
  deleted: true,
  deletedAt: 8,
);
const purgedItem = ItemRecord.purged(id: 'i3', deletedAt: 9);

final sampleRecords = Snapshot(
  device: 'export',
  writtenAt: 0,
  places: {livePlace.id: livePlace, removedPlace.id: removedPlace},
  items: {
    liveItem.id: liveItem,
    deletedItem.id: deletedItem,
    purgedItem.id: purgedItem,
  },
);

/// Three photos of different sizes, as (id, bytes).
final samplePhotos = [
  ('ph1', fakeJpeg(1600, 1200, seed: 1, bodyBytes: 300)),
  ('ph3', fakeJpeg(800, 600, seed: 2, bodyBytes: 50)),
  ('ph4', fakeJpeg(640, 480, seed: 3, bodyBytes: 1000)),
];

PhotoInfo infoOf(String id, Uint8List bytes, {String ext = '.jpg'}) =>
    PhotoInfo(
      id: id,
      size: bytes.length,
      sha256: sha256.convert(bytes).toString(),
      ext: ext,
    );

ExportData sampleData({
  List<(String, Uint8List)>? photos,
  int missingPhotos = 1,
}) => ExportData(
  records: sampleRecords,
  photos: [for (final (id, bytes) in photos ?? samplePhotos) infoOf(id, bytes)],
  missingPhotos: missingPhotos,
);

ExportHeader plainHeader({PhotoChoice photos = PhotoChoice.compressed}) =>
    ExportHeader(
      format: ExportHeader.currentFormat,
      madeAt: DateTime.utc(2026, 12, 30, 10).millisecondsSinceEpoch,
      appVersion: exportAppVersion,
      photos: photos,
    );

/// Writes a whole export: header, data, photos, end.
Future<File> writeExport(
  Directory dir, {
  String name = 'export.wit',
  ExportHeader? header,
  ExportData? data,
  List<(String, Uint8List)>? photos,
  DataKey? key,
}) async {
  final file = File('${dir.path}/$name');
  final writer = ExportWriter(file, header ?? plainHeader(), key: key);
  await writer.writeData(data ?? sampleData(photos: photos));
  for (final (id, bytes) in photos ?? samplePhotos) {
    await writer.writePhoto(id, bytes);
  }
  await writer.finish();
  return file;
}

/// A protected header and its key, for [passphrase].
Future<(ExportHeader, DataKey)> protectedHeader(
  Kdf kdf, {
  String passphrase = 'a long enough passphrase',
}) async {
  final (protection, key) = await ExportProtection.create(
    Passphrase.strong(passphrase),
    kdf,
  );
  final plain = plainHeader();
  return (
    ExportHeader(
      format: plain.format,
      madeAt: plain.madeAt,
      appVersion: plain.appVersion,
      photos: plain.photos,
      protection: protection,
    ),
    key,
  );
}

/// Opens, reads the data and every photo, as an import does.
Future<(ExportReader, ExportData, List<(String, Uint8List)>)> readExport(
  File file, {
  Passphrase? passphrase,
  Kdf? kdf,
}) async {
  final reader = await ExportReader.open(file);
  try {
    if (passphrase != null) await reader.unlock(passphrase, kdf!);
    final data = await reader.readData();
    final photos = await reader.photos().toList();
    return (reader, data, photos);
  } finally {
    await reader.close();
  }
}

/// The offsets where each part of an export starts: magic, format, header
/// length, header, then each entry (kind byte), and the file length.
List<int> entryOffsets(Uint8List bytes) {
  final offsets = <int>[0, 4, 5];
  final headerLength = _u32(bytes, 5);
  var at = 9 + headerLength;
  offsets.add(9);
  while (at < bytes.length) {
    offsets.add(at);
    at += 5 + _u32(bytes, at + 1);
  }
  offsets.add(bytes.length);
  return offsets;
}

int _u32(Uint8List bytes, int at) =>
    (bytes[at] << 24) |
    (bytes[at + 1] << 16) |
    (bytes[at + 2] << 8) |
    bytes[at + 3];
