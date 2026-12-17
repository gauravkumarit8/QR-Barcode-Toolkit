/// Web pages that describe a scanned retail barcode. The app only builds the
/// address; the phone's browser opens it, so nothing is sent from the app
/// itself and no account or key is involved.
class ProductLookup {
  /// ISBN-13 book numbers are EAN-13 codes that start with 978 or 979.
  static bool isIsbn13(String value) =>
      value.length == 13 &&
      RegExp(r'^97[89]\d{10}$').hasMatch(value) &&
      _hasValidEanCheckDigit(value);

  /// The Open Library page for a book, or null when [value] is not an ISBN-13.
  static Uri? bookPage(String value) =>
      isIsbn13(value) ? Uri.https('openlibrary.org', '/isbn/$value') : null;

  /// The Open Food Facts page for a food or drink barcode (EAN-13/8, UPC-A),
  /// or null when [value] is not a plain number of one of those lengths.
  /// Open Food Facts only knows food, so the page may say "not found" for
  /// other products.
  static Uri? foodPage(String value) {
    if (!RegExp(r'^\d+$').hasMatch(value)) return null;
    if (![8, 12, 13].contains(value.length)) return null;
    return Uri.https('world.openfoodfacts.org', '/product/$value');
  }

  /// The code to use in a web or shop search. A UPC-E barcode (the short
  /// 8-digit kind) is written out in full as a 12-digit UPC-A, which is how
  /// shops and databases list it; anything else is returned unchanged.
  static String searchCode(String value, {required bool upcE}) =>
      upcE ? (expandUpcE(value) ?? value) : value;

  /// Writes a UPC-E code (number system 0 or 1, six digits, check digit) as a
  /// 12-digit UPC-A, or returns null when [value] is not that shape.
  static String? expandUpcE(String value) {
    if (!RegExp(r'^[01]\d{7}$').hasMatch(value)) return null;
    final n = value[0];
    final x = value.substring(1, 7); // the six digits X1..X6
    final check = value[7];
    final last = x[5];
    final String body;
    if ('012'.contains(last)) {
      body = '$n${x.substring(0, 2)}${last}0000${x.substring(2, 5)}';
    } else if (last == '3') {
      body = '$n${x.substring(0, 3)}00000${x.substring(3, 5)}';
    } else if (last == '4') {
      body = '$n${x.substring(0, 4)}00000${x[4]}';
    } else {
      body = '$n${x.substring(0, 5)}0000$last';
    }
    return '$body$check';
  }

  /// Google search for [text] (a barcode number or any scanned text).
  static Uri webSearch(String text) =>
      Uri.https('www.google.com', '/search', {'q': text});

  /// Google Shopping results for [code]. `udm=28` is Google's current address
  /// for the Shopping view (the older `tbm=shop` is redirected to it).
  static Uri shoppingSearch(String code) =>
      Uri.https('www.google.com', '/search', {'udm': '28', 'q': code});

  /// The Amazon site for a country (a two-letter region such as "IN"), or null
  /// where this app has no Amazon site to offer.
  static String? amazonDomain(String? countryCode) =>
      _amazonDomains[countryCode?.toUpperCase()];

  /// An Amazon search for [code] on the site for [countryCode], or null.
  static Uri? amazonSearch(String code, String? countryCode) {
    final domain = amazonDomain(countryCode);
    return domain == null ? null : Uri.https('www.$domain', '/s', {'k': code});
  }

  static const _amazonDomains = <String, String>{
    'US': 'amazon.com',
    'CA': 'amazon.ca',
    'MX': 'amazon.com.mx',
    'BR': 'amazon.com.br',
    'GB': 'amazon.co.uk',
    'IE': 'amazon.ie',
    'DE': 'amazon.de',
    'FR': 'amazon.fr',
    'ES': 'amazon.es',
    'IT': 'amazon.it',
    'NL': 'amazon.nl',
    'BE': 'amazon.com.be',
    'SE': 'amazon.se',
    'PL': 'amazon.pl',
    'TR': 'amazon.com.tr',
    'AE': 'amazon.ae',
    'SA': 'amazon.sa',
    'EG': 'amazon.eg',
    'ZA': 'amazon.co.za',
    'IN': 'amazon.in',
    'JP': 'amazon.co.jp',
    'AU': 'amazon.com.au',
    'SG': 'amazon.sg',
  };

  static bool _hasValidEanCheckDigit(String v) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = v.codeUnitAt(i) - 48;
      sum += i.isEven ? d : d * 3;
    }
    return (10 - sum % 10) % 10 == v.codeUnitAt(12) - 48;
  }
}
