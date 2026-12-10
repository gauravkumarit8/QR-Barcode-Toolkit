import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/pix_payload.dart';
import 'package:qr_barcode_toolkit/utils/scan_content.dart';

void main() {
  test('CRC-16/CCITT-FALSE matches the standard check value', () {
    expect(PixPayload.crc16('123456789'), '29B1');
  });

  group('keys', () {
    test('valid CPF, with or without punctuation', () {
      expect(PixPayload.normalizeKey('52998224725'), '52998224725');
      expect(PixPayload.normalizeKey('529.982.247-25'), '52998224725');
      expect(PixPayload.normalizeKey('111.444.777-35'), '11144477735');
    });

    test('a CPF with a wrong check digit or repeated digits is rejected', () {
      expect(PixPayload.normalizeKey('52998224726'), isNull);
      expect(PixPayload.normalizeKey('11111111111'), isNull);
    });

    test('valid CNPJ, with or without punctuation', () {
      expect(PixPayload.normalizeKey('11222333000181'), '11222333000181');
      expect(PixPayload.normalizeKey('11.222.333/0001-81'), '11222333000181');
      expect(PixPayload.normalizeKey('11222333000182'), isNull);
    });

    test('phone needs +55 and 10 or 11 digits', () {
      expect(PixPayload.normalizeKey('+55 (11) 91234-5678'), '+5511912345678');
      expect(PixPayload.normalizeKey('+5511912345678'), '+5511912345678');
      expect(PixPayload.normalizeKey('+1 555 123 4567'), isNull);
    });

    test('email is lower-cased; a random key keeps its shape', () {
      expect(PixPayload.normalizeKey('Loja@Example.com'), 'loja@example.com');
      expect(
        PixPayload.normalizeKey('123E4567-E89B-12D3-A456-426655440000'),
        '123e4567-e89b-12d3-a456-426655440000',
      );
      expect(PixPayload.normalizeKey('not a key'), isNull);
      expect(PixPayload.keyError(''), isNull);
      expect(PixPayload.keyError('nope'), isNotNull);
    });
  });

  group('amount', () {
    test('formats to two decimals and accepts a comma', () {
      expect(PixPayload.normalizeAmount(''), '');
      expect(PixPayload.normalizeAmount('10'), '10.00');
      expect(PixPayload.normalizeAmount('10,5'), '10.50');
      expect(PixPayload.normalizeAmount('25.99'), '25.99');
      expect(PixPayload.normalizeAmount('007'), '7.00');
    });

    test('rejects zero, negatives and too many decimals', () {
      expect(PixPayload.normalizeAmount('0'), isNull);
      expect(PixPayload.normalizeAmount('0,00'), isNull);
      expect(PixPayload.normalizeAmount('-5'), isNull);
      expect(PixPayload.normalizeAmount('1.234'), isNull);
      expect(PixPayload.amountError('abc'), isNotNull);
    });
  });

  group('build', () {
    test('matches a payload built independently', () {
      final code = PixPayload.build(
        key: '52998224725',
        name: 'Fulano de Tal',
        city: 'São Paulo',
        amount: '10,5',
      );
      expect(
        code,
        '00020101021126330014br.gov.bcb.pix011152998224725520400005303986540510.50'
        '5802BR5913FULANO DE TAL6009SAO PAULO62070503***63045FAA',
      );
    });

    test('without an amount the amount field is left out', () {
      final code = PixPayload.build(key: 'loja@example.com', name: 'Loja', city: 'Recife')!;
      expect(code.contains('540'), isFalse);
      expect(code.startsWith('000201010211'), isTrue);
      expect(code.endsWith(PixPayload.crc16(code.substring(0, code.length - 4))), isTrue);
    });

    test('missing or invalid parts give null', () {
      expect(PixPayload.build(key: 'x', name: 'A', city: 'B'), isNull);
      expect(PixPayload.build(key: '52998224725', name: '', city: 'B'), isNull);
      expect(PixPayload.build(key: '52998224725', name: 'A', city: ''), isNull);
      expect(PixPayload.build(key: '52998224725', name: 'A', city: 'B', amount: '0'), isNull);
    });

    test('long names and cities are cut to the allowed length', () {
      final code = PixPayload.build(
        key: '52998224725',
        name: 'A very long receiver name that goes on',
        city: 'A very long city name indeed',
      )!;
      final c = ScanContent.parse(code);
      expect(c.payment!.payeeName!.length, lessThanOrEqualTo(PixPayload.nameMax));
      expect(c.payment!.place!.length, lessThanOrEqualTo(PixPayload.cityMax));
    });

    test('a message is kept and a reference becomes the transaction id', () {
      final code = PixPayload.build(
        key: '52998224725',
        name: 'Loja',
        city: 'Recife',
        message: 'Pedido 42',
        reference: 'PED-42',
      )!;
      expect(code, contains('Pedido 42'));
      expect(code, contains('0505PED42'));
    });

    test('a code scans back as a payment with the right details', () {
      final code = PixPayload.build(
        key: '52998224725',
        name: 'Fulano de Tal',
        city: 'Sao Paulo',
        amount: '10,50',
      )!;
      final c = ScanContent.parse(code);
      expect(c.kind, ScanKind.payment);
      expect(c.payment!.scheme, 'emv');
      expect(c.payment!.payeeName, 'FULANO DE TAL');
      expect(c.payment!.amount, '10.50');
      expect(c.payment!.currency, 'BRL');
    });
  });
}
