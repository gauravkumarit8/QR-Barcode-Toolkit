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

  static bool _hasValidEanCheckDigit(String v) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = v.codeUnitAt(i) - 48;
      sum += i.isEven ? d : d * 3;
    }
    return (10 - sum % 10) % 10 == v.codeUnitAt(12) - 48;
  }
}
