/// Builds Pix "static" payment codes (the BR Code, an EMVCo merchant QR) for
/// the Pix QR generator in Brazil.
///
/// Pure Dart (no Flutter) so it can be unit tested. The output is read back
/// by `ScanContent.parse`, and the tests check that round trip.
///
/// Only the Pix key, the receiver's name and city are required. When the
/// amount is left out, the payer types it in their bank app.
class PixPayload {
  static const int nameMax = 25;
  static const int cityMax = 15;
  static const int referenceMax = 25;

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _amount = RegExp(r'^\d{1,9}([.,]\d{0,2})?$');

  /// Checks a Pix key and returns it the way Pix expects it, or null when it
  /// is not a valid key. Accepts a CPF or CNPJ (with or without dots, dash and
  /// slash), a phone number starting with +55, an email, or a random key.
  static String? normalizeKey(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    if (t.contains('@')) {
      return (_email.hasMatch(t) && t.length <= 77) ? t.toLowerCase() : null;
    }
    if (_uuid.hasMatch(t)) return t.toLowerCase();
    if (t.startsWith('+')) {
      final digits = t.substring(1).replaceAll(RegExp(r'[\s\-().]'), '');
      return RegExp(r'^55\d{10,11}$').hasMatch(digits) ? '+$digits' : null;
    }
    final compact = t.replaceAll(RegExp(r'[.\-/\s]'), '').toUpperCase();
    if (_validCpf(compact) || _validCnpj(compact)) return compact;
    return null;
  }

  static String? keyError(String value) {
    if (value.trim().isEmpty || normalizeKey(value) != null) return null;
    return 'Enter a CPF, CNPJ, phone (+55...), email or random Pix key';
  }

  /// Returns '' when [raw] is empty (the payer chooses), the amount as
  /// "10.50" when valid, or null when it is not a positive amount with at
  /// most 2 decimals. A comma works as the decimal mark.
  static String? normalizeAmount(String raw) {
    final v = raw.trim().replaceAll(',', '.');
    if (v.isEmpty) return '';
    if (!_amount.hasMatch(raw.trim())) return null;
    final clean = v.endsWith('.') ? v.substring(0, v.length - 1) : v;
    final parts = clean.split('.');
    final whole = int.parse(parts[0]);
    final fraction = (parts.length > 1 ? parts[1] : '').padRight(2, '0');
    if (whole * 100 + int.parse(fraction) <= 0) return null;
    return '$whole.$fraction';
  }

  static String? amountError(String value) {
    return normalizeAmount(value) == null ? 'Enter an amount like 25 or 25,50' : null;
  }

  /// Returns the Pix code text, or null when the key, name, city or amount is
  /// missing or invalid.
  static String? build({
    required String key,
    required String name,
    required String city,
    String amount = '',
    String reference = '',
    String message = '',
  }) {
    final k = normalizeKey(key);
    if (k == null) return null;
    final am = normalizeAmount(amount);
    if (am == null) return null;
    final n = _ascii(name, nameMax, upper: true);
    final c = _ascii(city, cityMax, upper: true);
    if (n.isEmpty || c.isEmpty) return null;

    var txid = reference.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (txid.length > referenceMax) txid = txid.substring(0, referenceMax);
    if (txid.isEmpty) txid = '***';

    // The merchant-account field holds at most 99 characters in total.
    final room = 99 - _f('00', 'br.gov.bcb.pix').length - _f('01', k).length - 4;
    final cap = room < 40 ? room : 40;
    final note = cap > 0 ? _ascii(message, cap, upper: false) : '';

    final account = _f('00', 'br.gov.bcb.pix') + _f('01', k) + (note.isEmpty ? '' : _f('02', note));
    final body = '000201' // format version
        '010211' // static code, can be paid again and again
        '${_f('26', account)}'
        '52040000' // merchant category: not specified
        '5303986' // currency: BRL
        '${am.isEmpty ? '' : _f('54', am)}'
        '5802BR'
        '${_f('59', n)}'
        '${_f('60', c)}'
        '${_f('62', _f('05', txid))}'
        '6304';
    return '$body${crc16(body)}';
  }

  /// CRC-16/CCITT-FALSE, as the Pix standard requires. Four upper-case hex digits.
  static String crc16(String data) {
    var crc = 0xFFFF;
    for (final byte in data.codeUnits) {
      crc ^= byte << 8;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1;
        crc &= 0xFFFF;
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  /// One field: 2-digit tag, 2-digit length, value.
  static String _f(String tag, String value) =>
      '$tag${value.length.toString().padLeft(2, '0')}$value';

  static const _accented = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  static const _plain = 'aaaaaeeeeiiiiooooouuuucnaaaaaeeeeiiiiooooouuuucn';

  /// Plain ASCII, as banks expect in names and cities: accents are removed,
  /// other symbols dropped, spaces collapsed, and the result cut to [max].
  static String _ascii(String s, int max, {required bool upper}) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final ch = String.fromCharCode(r);
      final i = _accented.indexOf(ch);
      if (i >= 0) {
        b.write(_plain[i]);
      } else if (r >= 32 && r < 127) {
        b.write(ch);
      }
    }
    var out = b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (upper) out = out.toUpperCase();
    return out.length <= max ? out : out.substring(0, max).trim();
  }

  static bool _validCpf(String s) {
    if (!RegExp(r'^\d{11}$').hasMatch(s)) return false;
    if (RegExp(r'^(\d)\1{10}$').hasMatch(s)) return false;
    final d = s.codeUnits.map((c) => c - 48).toList();
    int check(int n) {
      var sum = 0;
      for (var i = 0; i < n; i++) {
        sum += d[i] * (n + 1 - i);
      }
      final r = (sum * 10) % 11;
      return r == 10 ? 0 : r;
    }

    return check(9) == d[9] && check(10) == d[10];
  }

  /// CNPJ, including the newer ones that contain letters (each character
  /// counts as its code minus 48).
  static bool _validCnpj(String s) {
    if (!RegExp(r'^[0-9A-Z]{12}\d{2}$').hasMatch(s)) return false;
    if (RegExp(r'^0{14}$').hasMatch(s)) return false;
    final v = s.codeUnits.map((c) => c - 48).toList();
    int check(List<int> weights) {
      var sum = 0;
      for (var i = 0; i < weights.length; i++) {
        sum += v[i] * weights[i];
      }
      final r = sum % 11;
      return r < 2 ? 0 : 11 - r;
    }

    return check(const [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]) == v[12] &&
        check(const [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]) == v[13];
  }
}
