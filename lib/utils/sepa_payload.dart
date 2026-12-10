/// Builds the European "EPC QR" (also called SEPA or GiroCode): a code that
/// fills in a euro bank transfer in the payer's banking app.
///
/// Pure Dart (no Flutter) so it can be unit tested. Format: EPC069-12,
/// version 002 (the bank's BIC may be left empty inside the SEPA area).
class SepaPayload {
  static const int nameMax = 70;
  static const int textMax = 140;

  static final RegExp _bic = RegExp(r'^[A-Z]{4}[A-Z]{2}[A-Z0-9]{2}([A-Z0-9]{3})?$');
  static final RegExp _amount = RegExp(r'^\d{1,9}([.,]\d{0,2})?$');

  static String _compact(String iban) => iban.replaceAll(RegExp(r'\s'), '').toUpperCase();

  /// Checks the IBAN's format and its check digits (mod 97).
  static bool isValidIban(String raw) {
    final s = _compact(raw);
    if (!RegExp(r'^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$').hasMatch(s)) return false;
    final rearranged = s.substring(4) + s.substring(0, 4);
    var rem = 0;
    for (final c in rearranged.codeUnits) {
      final v = c <= 57 ? c - 48 : c - 55; // 0-9 stay, A=10 ... Z=35
      rem = (v < 10 ? rem * 10 + v : rem * 100 + v) % 97;
    }
    return rem == 1;
  }

  static String? ibanError(String value) {
    if (value.trim().isEmpty || isValidIban(value)) return null;
    return 'This IBAN does not look right. Check each digit.';
  }

  static String? bicError(String value) {
    final v = value.trim().toUpperCase();
    if (v.isEmpty || _bic.hasMatch(v)) return null;
    return 'A BIC has 8 or 11 letters and digits';
  }

  /// '' when empty, the amount as "12.50" when valid, or null when invalid.
  static String? normalizeAmount(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return '';
    if (!_amount.hasMatch(v)) return null;
    final clean = v.replaceAll(',', '.');
    final trimmed = clean.endsWith('.') ? clean.substring(0, clean.length - 1) : clean;
    final parts = trimmed.split('.');
    final whole = int.parse(parts[0]);
    final fraction = (parts.length > 1 ? parts[1] : '').padRight(2, '0');
    if (whole * 100 + int.parse(fraction) <= 0) return null;
    return '$whole.$fraction';
  }

  static String? amountError(String value) {
    return normalizeAmount(value) == null ? 'Enter an amount like 25 or 25,50' : null;
  }

  /// Returns the EPC QR text, or null when the name, IBAN, BIC or amount is
  /// missing or invalid. The currency is always euro.
  static String? build({
    required String name,
    required String iban,
    String bic = '',
    String amount = '',
    String reference = '',
  }) {
    final n = _tidy(name, nameMax);
    if (n.isEmpty || !isValidIban(iban)) return null;
    final b = bic.trim().toUpperCase();
    if (b.isNotEmpty && !_bic.hasMatch(b)) return null;
    final am = normalizeAmount(amount);
    if (am == null) return null;

    final lines = <String>[
      'BCD', // service tag
      '002', // version
      '1', // character set: UTF-8
      'SCT', // SEPA credit transfer
      b,
      n,
      _compact(iban),
      am.isEmpty ? '' : 'EUR$am',
      '', // purpose code
      '', // structured reference
      _tidy(reference, textMax), // free-text reference
    ];
    while (lines.length > 8 && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n');
  }

  /// Turns control characters into spaces, collapses whitespace and cuts to
  /// [max] characters (whole code points).
  static String _tidy(String s, int max) {
    final t = s
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final runes = t.runes;
    return runes.length <= max ? t : String.fromCharCodes(runes.take(max)).trim();
  }
}
