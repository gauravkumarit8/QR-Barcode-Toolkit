import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/l10n/translations.dart';
import 'package:qr_barcode_toolkit/utils/link_safety.dart';
import 'package:qr_barcode_toolkit/utils/scan_content.dart';
import 'package:qr_barcode_toolkit/utils/scan_notices.dart';

/// Every safety warning has to read properly in every language: a missing
/// translation would show the raw key, and a missing value would show "{...}".
void main() {
  void expectReadable(String lang, String key, Map<String, Object?> args) {
    final text = Translations.lookup(lang, key, args);
    expect(text, isNot(key), reason: '$lang $key');
    expect(text.contains('{'), isFalse, reason: '$lang $key has an unfilled placeholder: $text');
    expect(text.trim(), isNotEmpty, reason: '$lang $key');
  }

  test('every link issue reads properly in every language', () {
    const urls = [
      'http://192.168.0.1/', 'https://xn--pple-43d.com', 'http://paypal.com@evil.example/',
      'https://bit.ly/x', 'https://a.b.c.d.example.com', 'http://example.com',
      'https://paypal.com.evil.example', 'https://paypa1.com', 'https://paypal.xyz',
      'https://paypal-login.com', 'https://goggle.com', 'https://mybank.zip',
      'https://a-b-c-d-e.example',
    ];
    final keys = <String>{};
    for (final u in urls) {
      for (final issue in LinkSafety.assess(Uri.parse(u)).issues) {
        keys.add(issue.key);
        for (final lang in Translations.languageCodes) {
          expectReadable(lang, issue.key, issue.args);
        }
      }
    }
    expect(keys.length, 13, reason: 'the sample URLs should exercise all 13 link issues: $keys');
  });

  test('every scan notice reads properly in every language', () {
    const samples = [
      'bitcoin:bc1qexample',
      'otpauth://totp/Acme:me?secret=ABC',
      'SMSTO:12345:STOP ALL',
      'WIFI:T:nopass;S:Cafe;;',
      'WIFI:T:WEP;S:Old;P:12345;;',
      'BEGIN:VCARD\nVERSION:3.0\nFN:Test\nURL:http://192.168.0.1/x\nEND:VCARD',
      'BCD\n002\n1\nSCT\n\nMax Mustermann\nDE89370400440532013000\nEUR12.50',
      'BCD\n002\n1\nSCT\n\nMax Mustermann\nDE89370400440532013000\n',
    ];
    final keys = <String>{};
    for (final raw in samples) {
      for (final n in ScanNotices.forContent(ScanContent.parse(raw))) {
        keys.add(n.key);
        for (final lang in Translations.languageCodes) {
          final text = n.text((k, a) => Translations.lookup(lang, k, a));
          expect(text.contains('{'), isFalse, reason: '$lang ${n.key}: $text');
          expect(text, isNot(n.key), reason: '$lang ${n.key}');
        }
      }
    }
    expect(keys.length, 8, reason: 'the samples should exercise all 8 notices: $keys');
  });

  test('payment warnings read properly in every language and match the English getter', () {
    final collect = ScanContent.parse('upi://collect?pa=a@b&pn=X').payment!;
    final pay = ScanContent.parse('upi://pay?pa=a@b&pn=X').payment!;
    for (final lang in Translations.languageCodes) {
      expectReadable(lang, 'scan.payWarningCollect', const {});
      expectReadable(lang, 'scan.payWarningRequest', const {});
    }
    expect(Translations.lookup('en', collect.warningKey), collect.warning);
    expect(Translations.lookup('en', pay.warningKey), pay.warning);
  });
}
