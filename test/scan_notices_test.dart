import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/scan_content.dart';
import 'package:qr_barcode_toolkit/utils/scan_notices.dart';

List<String> notices(String raw) =>
    [for (final n in ScanNotices.forContent(ScanContent.parse(raw))) n.english];

void main() {
  group('crypto and authenticator codes', () {
    test('a bitcoin payment request is flagged', () {
      final n = notices('bitcoin:bc1qexample?amount=0.01');
      expect(n, hasLength(1));
      expect(n.single, contains('cryptocurrency'));
    });

    test('an authenticator setup code is flagged', () {
      final n = notices('otpauth://totp/Acme:me?secret=ABC');
      expect(n, hasLength(1));
      expect(n.single, contains('two-factor'));
    });

    test('ordinary text and links get no notice', () {
      expect(notices('hello world'), isEmpty);
      expect(notices('https://example.com'), isEmpty);
    });
  });

  group('text messages', () {
    test('a pre-written message is flagged', () {
      final n = notices('SMSTO:12345:STOP ALL');
      expect(n, hasLength(1));
      expect(n.single, contains('text message'));
    });

    test('a message with no body is not', () {
      expect(notices('SMSTO:12345'), isEmpty);
    });
  });

  group('Wi-Fi', () {
    test('an open network is flagged', () {
      final n = notices('WIFI:T:nopass;S:Cafe;;');
      expect(n.single, contains('no password'));
    });

    test('WEP is flagged', () {
      expect(notices('WIFI:T:WEP;S:Old;P:12345;;').single, contains('WEP'));
    });

    test('WPA is fine', () {
      expect(notices('WIFI:T:WPA;S:Home;P:secret123;;'), isEmpty);
    });
  });

  group('contact cards', () {
    String card(String url) =>
        'BEGIN:VCARD\nVERSION:3.0\nFN:Test Person\nURL:$url\nEND:VCARD';

    test('a suspicious website in a card is flagged', () {
      final n = notices(card('http://192.168.0.1/x'));
      expect(n, hasLength(1));
      expect(n.single, contains('192.168.0.1'));
    });

    test('a normal website is not', () {
      expect(notices(card('https://acme.example')), isEmpty);
    });
  });
}
