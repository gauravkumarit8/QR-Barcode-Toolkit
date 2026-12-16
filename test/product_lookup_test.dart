import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/product_lookup.dart';

void main() {
  group('ISBN', () {
    test('a valid ISBN-13 gets an Open Library page', () {
      expect(ProductLookup.isIsbn13('9780306406157'), isTrue);
      expect(ProductLookup.bookPage('9780306406157').toString(),
          'https://openlibrary.org/isbn/9780306406157');
    });

    test('a 978 number with a wrong check digit is not an ISBN', () {
      expect(ProductLookup.isIsbn13('9780306406158'), isFalse);
      expect(ProductLookup.bookPage('9780306406158'), isNull);
    });

    test('an ordinary product barcode is not an ISBN', () {
      expect(ProductLookup.isIsbn13('4006381333931'), isFalse);
    });
  });

  group('food page', () {
    test('EAN-13, UPC-A and EAN-8 numbers get a page', () {
      expect(ProductLookup.foodPage('4006381333931').toString(),
          'https://world.openfoodfacts.org/product/4006381333931');
      expect(ProductLookup.foodPage('036000291452'), isNotNull);
      expect(ProductLookup.foodPage('96385074'), isNotNull);
    });

    test('other lengths and non-numbers get none', () {
      expect(ProductLookup.foodPage('12345'), isNull);
      expect(ProductLookup.foodPage('40063813339AB'), isNull);
    });
  });
}
