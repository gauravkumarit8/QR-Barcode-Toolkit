import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/l10n/translations.dart';
import 'package:qr_barcode_toolkit/utils/code_payloads.dart';
import 'package:qr_barcode_toolkit/utils/pix_payload.dart';
import 'package:qr_barcode_toolkit/utils/sepa_payload.dart';
import 'package:qr_barcode_toolkit/utils/upi_link.dart';

/// The field checks return a translation key, not a sentence. Each one has to
/// exist in every language, or a user would see the raw key under the field.
void main() {
  test('every field error is a translation key that reads properly in every language', () {
    final keys = <String>{
      CodePayloads.emailError('nope')!,
      CodePayloads.locationError('hello')!,
      CodePayloads.whatsappError('12')!,
      UpiLink.vpaError('x')!,
      UpiLink.amountError('abc')!,
      PixPayload.keyError('nope')!,
      PixPayload.amountError('abc')!,
      SepaPayload.ibanError('DE89370400440532013001')!,
      SepaPayload.bicError('ABC')!,
      SepaPayload.amountError('abc')!,
    };
    expect(keys.length, 9, reason: 'Pix and SEPA share the amount message: $keys');
    for (final key in keys) {
      expect(key, startsWith('gen.err'));
      for (final lang in Translations.languageCodes) {
        final text = Translations.lookup(lang, key);
        expect(text, isNot(key), reason: '$lang $key');
        expect(text.trim(), isNotEmpty, reason: '$lang $key');
      }
    }
  });

  test('valid values give no error', () {
    expect(CodePayloads.emailError('a@b.com'), isNull);
    expect(CodePayloads.whatsappError('+91 98765 43210'), isNull);
    expect(UpiLink.vpaError('name@bank'), isNull);
    expect(PixPayload.keyError('52998224725'), isNull);
    expect(SepaPayload.ibanError('DE89370400440532013000'), isNull);
  });
}
