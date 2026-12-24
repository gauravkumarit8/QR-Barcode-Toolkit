import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Text drawn by Flutter as a picture, for scripts the PDF fonts cannot write.
/// Flutter uses the phone's own fonts and joins letters correctly (Hindi,
/// Arabic, Thai and so on), which the PDF library does not.
class TextImage {
  final Uint8List png;

  /// Size on the page, in PDF points.
  final double width;
  final double height;

  const TextImage(this.png, this.width, this.height);

  /// Pixels per point. 4 gives about 290 dpi in print.
  static const _scale = 4.0;

  static final _rtl = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');

  /// Returns null when the text cannot be drawn.
  static Future<TextImage?> render(
    String text, {
    required double fontSize,
    required double maxWidth,
    bool bold = false,
    int color = 0xFF000000,
    int maxLines = 2,
  }) async {
    try {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize * _scale,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            color: Color(color),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: _rtl.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr,
        maxLines: maxLines,
        ellipsis: '\u2026',
      )..layout(maxWidth: maxWidth * _scale);
      final w = painter.width.ceil();
      final h = painter.height.ceil();
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), Offset.zero);
      final picture = recorder.endRecording();
      final image = await picture.toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      painter.dispose();
      if (data == null) return null;
      return TextImage(data.buffer.asUint8List(), w / _scale, h / _scale);
    } catch (_) {
      return null;
    }
  }
}
