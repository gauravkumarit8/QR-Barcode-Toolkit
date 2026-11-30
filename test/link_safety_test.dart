import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/link_safety.dart';

LinkAssessment check(String url) => LinkSafety.assess(Uri.parse(url));

void main() {
  group('LinkSafety.assess', () {
    test('an ordinary https link has no red flags', () {
      final a = check('https://example.com/menu?table=4');
      expect(a.level, LinkLevel.none);
      expect(a.reasons, isEmpty);
      expect(LinkSafety.checkReason(Uri.parse('https://example.com')), isNull);
    });

    test('a shortened link is a caution', () {
      expect(check('https://bit.ly/3abcdef').level, LinkLevel.caution);
    });

    test('plain http is a caution', () {
      final a = check('http://example.com');
      expect(a.level, LinkLevel.caution);
      expect(a.reasons.single, contains('not encrypted'));
    });

    test('a very long address is a caution', () {
      expect(check('https://a.b.c.d.example.com/x').level, LinkLevel.caution);
    });

    test('a raw IP address is danger', () {
      expect(check('https://192.168.1.1/login').level, LinkLevel.danger);
    });

    test('an IPv6 address is danger', () {
      expect(check('http://[::1]/').level, LinkLevel.danger);
    });

    test('look-alike (punycode) hosts are danger', () {
      expect(check('https://xn--pple-43d.com').level, LinkLevel.danger);
    });

    test('a hidden-address trick is danger and listed first', () {
      final a = check('http://paypal.com@evil.example/login');
      expect(a.level, LinkLevel.danger);
      expect(a.reasons.first, contains('disguised'));
      // plain http is also reported, after the more serious reason
      expect(a.reasons.length, greaterThan(1));
      expect(LinkSafety.checkReason(Uri.parse('http://paypal.com@evil.example/')),
          contains('disguised'));
    });
  });

  group('LinkSafety.restOf', () {
    test('path, query and fragment, or empty for a bare host', () {
      expect(LinkSafety.restOf(Uri.parse('https://a.example/p?q=1#f')), '/p?q=1#f');
      expect(LinkSafety.restOf(Uri.parse('https://a.example/')), '');
    });
  });
}
