import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/scan_content.dart';
import 'package:qr_barcode_toolkit/utils/scan_notices.dart';
import 'package:qr_barcode_toolkit/utils/sepa_payload.dart';

void main() {
  group('IBAN', () {
    test('real IBANs pass, with or without spaces and in any case', () {
      expect(SepaPayload.isValidIban('DE89370400440532013000'), isTrue);
      expect(SepaPayload.isValidIban('de89 3704 0044 0532 0130 00'), isTrue);
      expect(SepaPayload.isValidIban('GB82 WEST 1234 5698 7654 32'), isTrue);
      expect(SepaPayload.isValidIban('FR1420041010050500013M02606'), isTrue);
    });

    test('a wrong digit, a short value or text fails', () {
      expect(SepaPayload.isValidIban('DE89370400440532013001'), isFalse);
      expect(SepaPayload.isValidIban('DE89'), isFalse);
      expect(SepaPayload.isValidIban('hello world'), isFalse);
      expect(SepaPayload.ibanError(''), isNull);
      expect(SepaPayload.ibanError('DE89370400440532013001'), isNotNull);
    });
  });

  group('BIC and amount', () {
    test('BIC has 8 or 11 characters', () {
      expect(SepaPayload.bicError(''), isNull);
      expect(SepaPayload.bicError('COBADEFFXXX'), isNull);
      expect(SepaPayload.bicError('cobadeff'), isNull);
      expect(SepaPayload.bicError('ABC'), isNotNull);
    });

    test('amount formats to two decimals and accepts a comma', () {
      expect(SepaPayload.normalizeAmount(''), '');
      expect(SepaPayload.normalizeAmount('12'), '12.00');
      expect(SepaPayload.normalizeAmount('12,5'), '12.50');
      expect(SepaPayload.normalizeAmount('0'), isNull);
      expect(SepaPayload.normalizeAmount('1.234'), isNull);
    });
  });

  group('build', () {
    test('a full code has the EPC lines in order', () {
      final code = SepaPayload.build(
        name: 'Max Mustermann',
        iban: 'de89 3704 0044 0532 0130 00',
        bic: 'cobadeff',
        amount: '12,5',
        reference: 'Invoice 7',
      )!;
      expect(code.split('\n'), [
        'BCD',
        '002',
        '1',
        'SCT',
        'COBADEFF',
        'Max Mustermann',
        'DE89370400440532013000',
        'EUR12.50',
        '',
        '',
        'Invoice 7',
      ]);
    });

    test('without amount or reference the trailing lines are dropped', () {
      final code = SepaPayload.build(name: 'Verein', iban: 'DE89370400440532013000')!;
      expect(code.split('\n'), [
        'BCD', '002', '1', 'SCT', '', 'Verein', 'DE89370400440532013000', '',
      ]);
    });

    test('missing or invalid parts give null', () {
      expect(SepaPayload.build(name: '', iban: 'DE89370400440532013000'), isNull);
      expect(SepaPayload.build(name: 'A', iban: 'DE89370400440532013001'), isNull);
      expect(SepaPayload.build(name: 'A', iban: 'DE89370400440532013000', bic: 'ABC'), isNull);
      expect(SepaPayload.build(name: 'A', iban: 'DE89370400440532013000', amount: 'x'), isNull);
    });

    test('a long name is cut to 70 characters', () {
      final code = SepaPayload.build(name: 'N' * 100, iban: 'DE89370400440532013000')!;
      expect(code.split('\n')[5].length, SepaPayload.nameMax);
    });
  });

  group('scan notice', () {
    test('a bank transfer code names the receiver, account and amount', () {
      final code = SepaPayload.build(
        name: 'Max Mustermann',
        iban: 'DE89370400440532013000',
        amount: '12.5',
      )!;
      final notices = [
        for (final n in ScanNotices.forContent(ScanContent.parse(code))) n.english,
      ];
      expect(notices, hasLength(1));
      expect(notices.single, contains('Max Mustermann'));
      expect(notices.single, contains('DE89370400440532013000'));
      expect(notices.single, contains('EUR12.50'));
    });

    test('ordinary text starting with other words gets no transfer notice', () {
      expect(ScanNotices.forContent(ScanContent.parse('BCD is a word\nand another line')), isEmpty);
    });
  });
}
