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
  group('imitated brands', () {
    test("a brand's own domain is fine", () {
      for (final url in [
        'https://www.paypal.com/signin',
        'https://docs.google.com/document',
        'https://www.google.co.in',
        'https://paypal.co.uk',
        'https://www.sbi.co.in',
      ]) {
        expect(check(url).level, LinkLevel.none, reason: url);
      }
    });

    test('look-alike spellings are danger', () {
      for (final url in [
        'https://paypa1.com',
        'https://g00gle.com',
        'https://rnicrosoft.com',
        'https://paypa1-login.com',
      ]) {
        final a = check(url);
        expect(a.level, LinkLevel.danger, reason: url);
        expect(a.reasons.first, contains('look-alike'), reason: url);
      }
    });

    test("a brand name in someone else's address is danger", () {
      for (final url in [
        'https://paypal.com.evil.example/login',
        'https://login.paypal.evil.example',
        'https://paypal.evil.co.uk',
      ]) {
        final a = check(url);
        expect(a.level, LinkLevel.danger, reason: url);
        expect(a.reasons.first, contains('different website'), reason: url);
      }
    });

    test('a brand on a cheap ending is danger', () {
      expect(check('https://paypal.xyz').level, LinkLevel.danger);
    });

    test('a brand inside a longer name, or a misspelling, is a caution', () {
      expect(check('https://paypal-login.com').level, LinkLevel.caution);
      expect(check('https://goggle.com').level, LinkLevel.caution);
    });

    test('words that merely contain a brand are not flagged', () {
      expect(check('https://amazonaws.com').level, LinkLevel.none);
    });
  });

  group('other signals', () {
    test('endings scammers favour are a caution', () {
      expect(check('https://mybank.zip').level, LinkLevel.caution);
    });

    test('many hyphens are a caution', () {
      expect(check('https://a-b-c-d-e.example').level, LinkLevel.caution);
    });
  });

  group('LinkSafety.looksLikePayment', () {
    bool pay(String url) => LinkSafety.looksLikePayment(Uri.parse(url));

    test('payment, parking and bill links are recognised', () {
      expect(pay('https://pay.example.com/start'), isTrue);
      expect(pay('https://example.com/parking/zone-12'), isTrue);
      expect(pay('https://example.com/checkout?id=3'), isTrue);
      expect(pay('https://paybyphone.example/'), isTrue);
      expect(pay('https://example.com/pay-fine'), isTrue);
    });

    test('ordinary links are not', () {
      expect(pay('https://example.com/menu?table=4'), isFalse);
      expect(pay('https://example.com/about'), isFalse);
      expect(pay('https://finest.example/'), isFalse);
    });
  });
}
