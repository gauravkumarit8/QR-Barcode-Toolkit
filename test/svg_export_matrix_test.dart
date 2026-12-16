import 'package:barcode/barcode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/svg_export.dart';

void main() {
  group('SvgExport.matrix (2D barcodes)', () {
    test('Data Matrix and Aztec make a square SVG', () {
      for (final barcode in [Barcode.dataMatrix(), Barcode.aztec()]) {
        final svg = SvgExport.matrix(barcode, 'Hello 123', square: true);
        expect(svg, contains('<svg'));
        expect(svg, contains('width="960.0" height="960.0"'));
      }
    });

    test('PDF417 makes a wide SVG', () {
      final svg = SvgExport.matrix(Barcode.pdf417(), 'Hello 123', square: false);
      expect(svg, contains('<svg'));
      expect(svg, contains('width="960.0" height="480.0"'));
    });

    test('no human-readable text is written', () {
      final svg = SvgExport.matrix(Barcode.dataMatrix(), 'Visible?', square: true);
      expect(svg, isNot(contains('Visible?')));
    });
  });
}
