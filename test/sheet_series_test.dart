import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/pdf_sheets.dart';

void main() {
  group('SheetItem.series', () {
    test('puts the number where # is, with a caption', () {
      final lines = SheetItem.series(
        caption: 'Table #',
        text: 'https://example.com/menu?t=#',
        from: 1,
        to: 3,
      );
      expect(lines, [
        'Table 1, https://example.com/menu?t=1',
        'Table 2, https://example.com/menu?t=2',
        'Table 3, https://example.com/menu?t=3',
      ]);
    });

    test('adds the number at the end when there is no #', () {
      expect(SheetItem.series(text: 'SHELF-', from: 9, to: 11), ['SHELF-9', 'SHELF-10', 'SHELF-11']);
    });

    test('pads with leading zeros', () {
      expect(SheetItem.series(text: 'A-#', from: 7, to: 8, digits: 3), ['A-007', 'A-008']);
    });

    test('the lines read back correctly through SheetItem.parse', () {
      final lines = SheetItem.series(caption: 'Table #', text: 'https://example.com/m?t=#', from: 1, to: 2);
      final items = SheetItem.parse(lines.join('\n'));
      expect(items.map((i) => i.label), ['Table 1', 'Table 2']);
      expect(items.map((i) => i.value), ['https://example.com/m?t=1', 'https://example.com/m?t=2']);
    });

    test('a caption the sheet could not read back is left out', () {
      // Contains a dot, so parse would take it for data, not a caption.
      final lines = SheetItem.series(caption: 'Mr. #', text: 'ID-#', from: 1, to: 1);
      expect(lines, ['ID-1']);
      final tooLong = SheetItem.series(caption: 'A very long caption that cannot fit #', text: 'ID-#', from: 1, to: 1);
      expect(tooLong, ['ID-1']);
    });

    test('unusable input gives no lines', () {
      expect(SheetItem.series(text: '  ', from: 1, to: 3), isEmpty);
      expect(SheetItem.series(text: 'x', from: 5, to: 3), isEmpty);
      expect(SheetItem.series(text: 'x', from: -1, to: 3), isEmpty);
      expect(SheetItem.series(text: 'x', from: 1, to: SheetItem.maxSeries + 1), isEmpty);
    });

    test('exactly the maximum is allowed', () {
      expect(SheetItem.series(text: 'x#', from: 1, to: SheetItem.maxSeries).length, SheetItem.maxSeries);
    });
  });
}
