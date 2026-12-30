import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/data_key.dart';
import 'package:whereisthat/crypto/seal.dart';
import 'package:whereisthat/sync/codec.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/jpeg.dart';

void main() {
  final key = DataKey.generate();
  final ring = KeyRing.empty.add(key);
  final compressed = Codec.encode({'items': [], 'device': 'd1'});

  group('CloudBlob', () {
    test('plain carries the gzip bytes unchanged', () {
      final blob = CloudBlob.plain(compressed);
      expect(blob.bytes, compressed.bytes);
      expect(blob.keyId, isNull);
      expect(blob.compressed, same(compressed));
      expect(
        CloudBlob.open(blob.bytes, ring, 'state-x.json.gz'),
        compressed.bytes,
      );
    });

    test('sealed carries the gzip bytes sealed, compression first', () {
      final blob = CloudBlob.sealed(compressed, key, 'state-x.json.gz');
      expect(blob.keyId, key.id);
      expect(Seal.isSealed(blob.bytes), isTrue);
      expect(blob.bytes.length, compressed.bytes.length + Seal.overhead);
      final opened = CloudBlob.open(blob.bytes, ring, 'state-x.json.gz');
      expect(opened, compressed.bytes);
      expect(Codec.decode(opened), {'items': [], 'device': 'd1'});
    });

    test('an off marker is sealed as its own kind', () {
      final blob = CloudBlob.sealed(
        compressed,
        key,
        'off-x.bin',
        kind: SealKind.off,
      );
      expect(
        () => CloudBlob.open(blob.bytes, ring, 'off-x.bin'),
        throwsA(isA<DamagedFile>()),
      );
      expect(
        CloudBlob.open(blob.bytes, ring, 'off-x.bin', kind: SealKind.off),
        compressed.bytes,
      );
    });

    test('a damaged or moved sealed file is DamagedFile', () {
      final blob = CloudBlob.sealed(compressed, key, 'state-x.json.gz');
      final copy = blob.bytes.sublist(0)..[40] ^= 1;
      expect(
        () => CloudBlob.open(copy, ring, 'state-x.json.gz'),
        throwsA(isA<DamagedFile>()),
      );
      expect(
        () => CloudBlob.open(blob.bytes, ring, 'state-y.json.gz'),
        throwsA(isA<DamagedFile>()),
      );
    });

    test('a key missing from the ring passes through as MissingKey', () {
      final blob = CloudBlob.sealed(compressed, key, 'state-x.json.gz');
      expect(
        () => CloudBlob.open(blob.bytes, KeyRing.empty, 'state-x.json.gz'),
        throwsA(isA<MissingKey>()),
      );
    });
  });

  group('CloudPhotoBlob', () {
    final photo = CompressedPhoto.fromJpeg(fakeJpeg(800, 600));

    test('plain carries the JPEG and its hash', () {
      final blob = CloudPhotoBlob.plain(photo);
      expect(blob.bytes, photo.bytes);
      expect(blob.sha256, photo.sha256);
      expect(blob.keyId, isNull);
      expect(CloudPhotoBlob.open(blob.bytes, ring, 'p1'), photo.bytes);
    });

    test('sealed carries the JPEG sealed, with no hash', () {
      final blob = CloudPhotoBlob.sealed(photo, key, 'p1');
      expect(blob.keyId, key.id);
      expect(blob.sha256, isNull);
      expect(blob.bytes.length, photo.bytes.length + Seal.overhead);
      expect(CloudPhotoBlob.open(blob.bytes, ring, 'p1'), photo.bytes);
    });

    test('a damaged or moved sealed photo is DamagedPhoto', () {
      final blob = CloudPhotoBlob.sealed(photo, key, 'p1');
      expect(
        () => CloudPhotoBlob.open(blob.bytes, ring, 'p2'),
        throwsA(isA<DamagedPhoto>()),
      );
    });

    test('a key missing from the ring passes through as MissingKey', () {
      final blob = CloudPhotoBlob.sealed(photo, key, 'p1');
      expect(
        () => CloudPhotoBlob.open(blob.bytes, KeyRing.empty, 'p1'),
        throwsA(isA<MissingKey>()),
      );
    });
  });
}
