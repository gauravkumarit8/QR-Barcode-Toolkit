import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/image_invert.dart';

/// A 4x1 image: two white pixels, then two black ones, saved as a PNG.
Future<String> _makeSamplePng() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 2, 1), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  canvas.drawRect(const ui.Rect.fromLTWH(2, 0, 2, 1), ui.Paint()..color = const ui.Color(0xFF000000));
  final image = await recorder.endRecording().toImage(4, 1);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${Directory.systemTemp.path}/sample_${DateTime.now().microsecondsSinceEpoch}.png');
  await file.writeAsBytes(data!.buffer.asUint8List());
  image.dispose();
  return file.path;
}

Future<List<int>> _pixel(String path, int x) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = x * 4;
  final out = [rgba.getUint8(i), rgba.getUint8(i + 1), rgba.getUint8(i + 2)];
  image.dispose();
  codec.dispose();
  return out;
}

void main() {
  testWidgets('inverted copy swaps light and dark', (tester) async {
    await tester.runAsync(() async {
      final original = await _makeSamplePng();
      final copy = await ImageInverter.invertedCopy(original);
      expect(copy, isNotNull);

      expect(await _pixel(original, 0), [255, 255, 255]);
      expect(await _pixel(original, 3), [0, 0, 0]);
      expect(await _pixel(copy!, 0), [0, 0, 0]);
      expect(await _pixel(copy, 3), [255, 255, 255]);

      File(original).deleteSync();
      File(copy).deleteSync();
    });
  });

  testWidgets('a missing or broken file gives null instead of throwing', (tester) async {
    await tester.runAsync(() async {
      expect(await ImageInverter.invertedCopy('/no/such/file.png'), isNull);
    });
  });
}
