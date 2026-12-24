import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/pdf_sheets.dart';
import 'package:qr_barcode_toolkit/utils/pdf_text_image.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SheetItem.parse', () {
    test('a caption before the first comma', () {
      final items = SheetItem.parse('Table 1, https://example.com/menu?t=1');
      expect(items.single.label, 'Table 1');
      expect(items.single.value, 'https://example.com/menu?t=1');
    });

    test('a line with no caption is captioned with its own text', () {
      final items = SheetItem.parse('https://example.com/a,b');
      expect(items.single.label, 'https://example.com/a,b');
      expect(items.single.value, 'https://example.com/a,b');
      final plain = SheetItem.parse('Hello');
      expect(plain.single.label, 'Hello');
      expect(plain.single.value, 'Hello');
    });

    test('blank lines are skipped and both line endings work', () {
      final items = SheetItem.parse('one\r\n\r\n  two  \n\nthree');
      expect(items.map((i) => i.value), ['one', 'two', 'three']);
    });

    test('a short word before a comma is taken as a caption', () {
      final item = SheetItem.parse('Hello, world').single;
      expect(item.label, 'Hello');
      expect(item.value, 'world');
    });

    test('an address or website before the comma is not a caption', () {
      expect(SheetItem.parse('www.example.com, extra').single.value, 'www.example.com, extra');
      expect(SheetItem.parse('me@example.com, extra').single.value, 'me@example.com, extra');
    });

    test('empty text gives no items', () {
      expect(SheetItem.parse(''), isEmpty);
      expect(SheetItem.parse('  \n \n'), isEmpty);
    });
  });

  group('PdfSheets', () {
    test('canEncode accepts normal text and rejects empty or huge text', () {
      expect(PdfSheets.canEncode('https://example.com'), isTrue);
      expect(PdfSheets.canEncode(''), isFalse);
      expect(PdfSheets.canEncode('x' * 5000), isFalse);
    });

    test('a sheet is a real PDF, including one that needs two pages', () async {
      final items = [for (var i = 1; i <= 13; i++) SheetItem('Table $i', 'https://example.com/t/$i')];
      final bytes = await PdfSheets.qrGrid(items);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(1000));
    });

    test('a Wi-Fi sign is a real PDF', () async {
      final bytes = await PdfSheets.wifiSign(
        qrData: 'WIFI:T:WPA;S:Cafe;P:secret123;H:false;;',
        ssid: 'Cafe',
        password: 'secret123',
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });

    test('text in other scripts is drawn as a PNG', () async {
      final image = await TextImage.render('नमस्ते', fontSize: 10, maxWidth: 150);
      expect(image, isNotNull);
      expect(image!.png.take(4), [0x89, 0x50, 0x4E, 0x47]);
      expect(image.width, lessThanOrEqualTo(151));
    });

    test('names and passwords in other scripts do not break the sign', () async {
      final bytes = await PdfSheets.wifiSign(
        qrData: 'WIFI:T:WPA;S:घर;P:पासवर्ड;H:false;;',
        ssid: 'घर',
        password: 'पासवर्ड',
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
