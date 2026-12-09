import '../l10n/translations.dart';
import 'link_safety.dart';
import 'scan_content.dart';

/// One extra warning under a scan result. It holds a translation key and its
/// values, not a finished sentence, so the screen can show it in the user's
/// language. [issue] is a link problem quoted inside the warning (for a
/// website in a contact card).
class ScanNotice {
  final String key;
  final Map<String, Object?> args;
  final LinkIssue? issue;

  const ScanNotice(this.key, [this.args = const {}, this.issue]);

  /// The finished text, using [t] to translate (for example the screen's
  /// `s.t`).
  String text(String Function(String key, Map<String, Object?> args) t) {
    final values = <String, Object?>{...args};
    final i = issue;
    if (i != null) values['reason'] = t(i.key, i.args);
    return t(key, values);
  }

  /// The English text (used by tests).
  String get english => text((k, a) => Translations.lookup('en', k, a));
}

/// Extra warnings to show under a scan result, beyond what the result card
/// already says. Pure Dart so it can be unit tested.
///
/// Like [LinkSafety], these are on-device red-flag checks. An empty list
/// means none of them fired, not that the code is safe.
class ScanNotices {
  static const _cryptoSchemes = [
    'bitcoin', 'ethereum', 'litecoin', 'bitcoincash', 'monero', 'dogecoin',
    'solana', 'tron', 'ripple', 'stellar',
  ];

  static List<ScanNotice> forContent(ScanContent c) {
    final out = <ScanNotice>[];
    final lower = c.raw.trim().toLowerCase();

    switch (c.kind) {
      case ScanKind.text:
        if (_cryptoSchemes.any((s) => lower.startsWith('$s:'))) {
          out.add(const ScanNotice('notice.crypto'));
        }
        final transfer = _bankTransfer(c.raw);
        if (transfer != null) out.add(transfer);
        if (lower.startsWith('otpauth:') || lower.startsWith('otpauth-migration:')) {
          out.add(const ScanNotice('notice.otpauth'));
        }
      case ScanKind.sms:
        if (_smsBody(c.uri).isNotEmpty) {
          out.add(const ScanNotice('notice.sms'));
        }
      case ScanKind.wifi:
        final w = c.wifi;
        if (w != null) {
          final sec = w.security.toUpperCase();
          if (sec == 'NOPASS' || sec.isEmpty) {
            out.add(const ScanNotice('notice.wifiOpen'));
          } else if (sec == 'WEP') {
            out.add(const ScanNotice('notice.wifiWep'));
          }
        }
      case ScanKind.contact:
        for (final raw in c.contact?.urls ?? const <String>[]) {
          final uri = _uriFor(raw);
          if (uri == null) continue;
          final a = LinkSafety.assess(uri);
          if (a.level != LinkLevel.none) {
            out.add(ScanNotice('notice.contactSite', {'host': uri.host}, a.issues.first));
          }
        }
      default:
        break;
    }
    return out;
  }

  /// A European bank-transfer code (EPC QR / "SEPA" / GiroCode): says who is
  /// being paid, so the user checks it before confirming in their bank app.
  static ScanNotice? _bankTransfer(String raw) {
    final lines = raw.trim().split(RegExp(r'\r?\n'));
    if (lines.length < 7 || lines[0].trim() != 'BCD' || lines[3].trim() != 'SCT') return null;
    final name = lines[5].trim();
    final iban = lines[6].trim();
    if (iban.isEmpty) return null;
    final amount = lines.length > 7 ? lines[7].trim() : '';
    final who = name.isEmpty ? iban : '$name ($iban)';
    return ScanNotice(
      amount.isEmpty ? 'notice.bankTransfer' : 'notice.bankTransferAmount',
      {'who': who, 'amount': amount},
    );
  }

  static String _smsBody(Uri? uri) {
    if (uri == null) return '';
    try {
      return uri.queryParameters['body'] ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Contact cards often hold a bare "acme.example"; give it a scheme so it
  /// can be checked like any other link.
  static Uri? _uriFor(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final uri = Uri.tryParse(t.contains('://') ? t : 'https://$t');
    if (uri == null || uri.host.isEmpty) return null;
    return uri;
  }
}
