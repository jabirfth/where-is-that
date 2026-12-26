import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/photo_codec.dart';

import '../support/jpeg.dart';

String sha(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  group('CompressedPhoto', () {
    test('a JPEG within the size bound is accepted, with its hash', () {
      final bytes = fakeJpeg(1600, 1200);
      final photo = CompressedPhoto.fromJpeg(bytes);
      expect(photo.bytes, bytes);
      expect(photo.sha256, sha(bytes));
      expect((photo.width, photo.height), (1600, 1200));
    });

    test('a JPEG larger than the bound is refused (FR-004)', () {
      expect(
        () => CompressedPhoto.fromJpeg(fakeJpeg(2133, 1200)),
        throwsA(isA<OversizedPhoto>()),
      );
    });

    test('bytes that are not a JPEG are refused', () {
      expect(
        () => CompressedPhoto.fromJpeg(Uint8List.fromList(utf8.encode('hi'))),
        throwsA(isA<DamagedPhoto>()),
      );
    });
  });

  group('PhotoCheck', () {
    final good = fakeJpeg(800, 600);

    test('a whole JPEG with its hash is usable', () {
      expect(PhotoCheck.isUsable(good, sha(good)), isTrue);
    });

    test('a wrong hash is not usable', () {
      expect(PhotoCheck.isUsable(good, sha([1, 2, 3])), isFalse);
    });

    test('a truncated JPEG is not usable, even with its own hash', () {
      final cut = Uint8List.sublistView(good, 0, good.length - 10);
      expect(PhotoCheck.isUsable(cut, sha(cut)), isFalse);
    });

    test('bytes that are not an image are not usable', () {
      final text = Uint8List.fromList(utf8.encode('not an image at all'));
      expect(PhotoCheck.isUsable(text, sha(text)), isFalse);
    });

    test('a JPEG without a frame header is not usable', () {
      final noFrame = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      expect(PhotoCheck.isUsable(noFrame, sha(noFrame)), isFalse);
    });
  });

  group('compression target (research.md, "Compressing a photo")', () {
    // The plugin scales by max(1, min(w / min, h / min)) after decoding
    // with inSampleSize: this replays it.
    (int, int) output(int width, int height) {
      final t = compressionTarget(width, height);
      final w = width ~/ t.inSampleSize;
      final h = height ~/ t.inSampleSize;
      final scale = [
        1.0,
        (w / t.minSide < h / t.minSide ? w : h) / t.minSide,
      ].reduce((a, b) => a > b ? a : b);
      return ((w / scale).floor(), (h / scale).floor());
    }

    for (final (w, h) in [
      (4000, 3000),
      (3000, 4000),
      (4000, 2250),
      (2250, 4000),
      (8160, 6120), // 50 MP
      (12000, 3000), // a panorama
      (1601, 1600),
    ]) {
      test('$w × $h: the longest side is at most 1600', () {
        final (ow, oh) = output(w, h);
        expect(ow > oh ? ow : oh, lessThanOrEqualTo(1600));
        expect(ow > oh ? ow : oh, greaterThan(1500));
      });
    }

    test('small photos are not enlarged', () {
      expect(output(1200, 900), (1200, 900));
      expect(compressionTarget(1200, 900).inSampleSize, 1);
    });

    test('the sample size keeps the short side above its target', () {
      for (final (w, h) in [(8160, 6120), (4000, 3000), (12000, 3000)]) {
        final t = compressionTarget(w, h);
        final short = w < h ? w : h;
        expect(short ~/ t.inSampleSize, greaterThanOrEqualTo(t.minSide));
        expect(short ~/ (t.inSampleSize * 2), lessThan(t.minSide));
      }
      expect(compressionTarget(8160, 6120).inSampleSize, 4);
    });
  });
}
