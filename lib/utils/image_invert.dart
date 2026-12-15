import 'dart:io';
import 'dart:ui' as ui;

/// Makes a colour-inverted copy of an image file, so a light-on-dark QR code
/// becomes dark-on-light, which is the form scanners read.
///
/// Android's code reader cannot read inverted codes, so the scan screen tries
/// this when a photo has no readable code. Uses only dart:ui, no extra
/// packages. Returns the path of the copy (the caller deletes it), or null if
/// anything goes wrong.
class ImageInverter {
  static const ui.ColorFilter _invert = ui.ColorFilter.matrix(<double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ]);

  static Future<String?> invertedCopy(String path) async {
    ui.Codec? codec;
    ui.Image? source;
    ui.Image? result;
    try {
      final bytes = await File(path).readAsBytes();
      codec = await ui.instantiateImageCodec(bytes);
      source = (await codec.getNextFrame()).image;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImage(source, ui.Offset.zero, ui.Paint()..colorFilter = _invert);
      final picture = recorder.endRecording();
      result = await picture.toImage(source.width, source.height);
      picture.dispose();

      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return null;
      final file = File(
        '${Directory.systemTemp.path}/inverted_scan_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return file.path;
    } catch (_) {
      return null;
    } finally {
      source?.dispose();
      result?.dispose();
      codec?.dispose();
    }
  }
}
