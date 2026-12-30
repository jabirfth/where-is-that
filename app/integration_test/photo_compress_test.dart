import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:whereisthat/sync/photo_codec.dart';

/// The real compressor on a phone (specs/005-photo-sync, SC-002).
///
/// Run with the phone connected: `flutter test integration_test`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final (name, width, height) in [
    ('a 12 MP photo', 4000, 3000),
    ('a 50 MP photo', 8160, 6120),
  ]) {
    testWidgets('$name: at most 1600 px, no EXIF, a fifth of the size', (
      tester,
    ) async {
      final original = await tester.runAsync(
        () => cameraLikeJpeg(width, height),
      );
      final file = File(
        '${Directory.systemTemp.path}/original-${width}x$height.jpg',
      );
      addTearDown(() => file.existsSync() ? file.deleteSync() : null);
      await file.writeAsBytes(original!);
      expect(hasExif(original), isTrue, reason: 'the original has EXIF');

      final watch = Stopwatch()..start();
      final copy = await tester.runAsync(
        () => const NativePhotoCompressor().compress(file),
      );
      watch.stop();
      // ignore: avoid_print
      print(
        'Compress $name: ${watch.elapsedMilliseconds} ms, '
        '${original.length} -> ${copy!.bytes.length} bytes '
        '(${(copy.bytes.length * 100 / original.length).toStringAsFixed(1)} %), '
        '${copy.width}x${copy.height}',
      );

      expect(max(copy.width, copy.height), lessThanOrEqualTo(maxPhotoSide));
      expect(copy.width > copy.height, width > height, reason: 'same shape');
      expect(hasExif(copy.bytes), isFalse);
      expect(
        copy.bytes.length,
        lessThanOrEqualTo(original.length ~/ 5),
        reason: '${copy.bytes.length} bytes from ${original.length}',
      );
    });
  }
}

/// A JPEG with fine detail everywhere, as a camera takes, and EXIF.
Future<Uint8List> cameraLikeJpeg(int width, int height) async {
  final random = Random(7);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final bounds = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRect(
    bounds,
    ui.Paint()
      ..shader = ui.Gradient.linear(bounds.topLeft, bounds.bottomRight, [
        const ui.Color(0xFF8D6E63),
        const ui.Color(0xFF90CAF9),
      ]),
  );
  final paint = ui.Paint();
  final spot = width / 200;
  for (var i = 0; i < 60000; i++) {
    paint.color = ui.Color(0x60000000 | random.nextInt(0xFFFFFF));
    canvas.drawCircle(
      ui.Offset(random.nextDouble() * width, random.nextDouble() * height),
      spot * (0.2 + random.nextDouble()),
      paint,
    );
  }
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final jpeg = await FlutterImageCompress.compressWithList(
    png!.buffer.asUint8List(),
    minWidth: width,
    minHeight: height,
    quality: 95,
  );
  return withExif(jpeg);
}

/// [jpeg] with a small EXIF block after its start marker.
Uint8List withExif(Uint8List jpeg) {
  const tiff = [
    ...[0x45, 0x78, 0x69, 0x66, 0, 0], // "Exif\0\0"
    ...[0x49, 0x49, 0x2A, 0, 8, 0, 0, 0], // little-endian, IFD at 8
    ...[0, 0, 0, 0, 0, 0], // no entries, no next IFD
  ];
  final length = tiff.length + 2;
  return Uint8List.fromList([
    ...jpeg.sublist(0, 2),
    0xFF,
    0xE1,
    length >> 8,
    length & 0xFF,
    ...tiff,
    ...jpeg.sublist(2),
  ]);
}

/// Whether [jpeg] holds an EXIF block before its image data.
bool hasExif(Uint8List jpeg) {
  var i = 2;
  while (i + 4 <= jpeg.length && jpeg[i] == 0xFF) {
    final marker = jpeg[i + 1];
    if (marker == 0xDA) return false; // image data starts
    final length = (jpeg[i + 2] << 8) | jpeg[i + 3];
    if (marker == 0xE1 &&
        i + 8 <= jpeg.length &&
        String.fromCharCodes(jpeg.sublist(i + 4, i + 8)) == 'Exif') {
      return true;
    }
    i += 2 + length;
  }
  return false;
}
