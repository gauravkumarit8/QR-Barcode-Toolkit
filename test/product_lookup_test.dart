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

  group('UPC-E', () {
    test('is written out as a 12-digit UPC-A (real example)', () {
      expect(ProductLookup.expandUpcE('04252614'), '042100005264');
    });

    test('each ending digit follows its own rule', () {
      expect(ProductLookup.expandUpcE('01234505'), '012000003455'); // ends 0
      expect(ProductLookup.expandUpcE('01234535'), '012300000455'); // ends 3
      expect(ProductLookup.expandUpcE('01234546'), '012340000056'); // ends 4
      expect(ProductLookup.expandUpcE('01234578'), '012345000078'); // ends 7
      for (final v in ['01234505', '01234535', '01234546', '01234578', '04252614']) {
        expect(ProductLookup.expandUpcE(v)!.length, 12);
      }
    });

    test('other numbers are left alone', () {
      expect(ProductLookup.expandUpcE('21234565'), isNull); // number system 2
      expect(ProductLookup.expandUpcE('0123456'), isNull); // 7 digits
      expect(ProductLookup.expandUpcE('0123456A'), isNull);
      expect(ProductLookup.searchCode('96385074', upcE: false), '96385074'); // EAN-8
      expect(ProductLookup.searchCode('04252614', upcE: true), '042100005264');
      expect(ProductLookup.searchCode('21234565', upcE: true), '21234565');
    });
  });

  group('search addresses', () {
    test('shopping uses the current udm=28 address', () {
      expect(ProductLookup.shoppingSearch('4006381333931').toString(),
          'https://www.google.com/search?udm=28&q=4006381333931');
    });

    test('web search encodes spaces and symbols', () {
      expect(ProductLookup.webSearch('blue pen & ink').queryParameters['q'], 'blue pen & ink');
      expect(ProductLookup.webSearch('a b').toString(), 'https://www.google.com/search?q=a+b');
    });

    test('Amazon follows the region, in any letter case', () {
      expect(ProductLookup.amazonSearch('4006381333931', 'IN').toString(),
          'https://www.amazon.in/s?k=4006381333931');
      expect(ProductLookup.amazonDomain('gb'), 'amazon.co.uk');
      expect(ProductLookup.amazonDomain('BR'), 'amazon.com.br');
    });

    test('no Amazon site is offered where there is none', () {
      expect(ProductLookup.amazonSearch('4006381333931', 'ID'), isNull);
      expect(ProductLookup.amazonSearch('4006381333931', null), isNull);
    });
  });
}
