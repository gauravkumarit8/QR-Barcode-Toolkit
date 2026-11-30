import 'link_safety.dart';
import 'scan_content.dart';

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

  static List<String> forContent(ScanContent c) {
    final out = <String>[];
    final lower = c.raw.trim().toLowerCase();

    switch (c.kind) {
      case ScanKind.text:
        if (_cryptoSchemes.any((s) => lower.startsWith('$s:'))) {
          out.add("This is a cryptocurrency payment request. Crypto payments can't be reversed, so only continue if you know exactly who you are paying.");
        }
        if (lower.startsWith('otpauth:') || lower.startsWith('otpauth-migration:')) {
          out.add('This code sets up two-factor login codes. Only scan it for an account you set up yourself, and never share it: anyone who has it can generate your login codes.');
        }
      case ScanKind.sms:
        if (_smsBody(c.uri).isNotEmpty) {
          out.add('Opening this will prepare a text message you did not write. Read it carefully before sending: scammers use pre-written messages to sign people up to paid services.');
        }
      case ScanKind.wifi:
        final w = c.wifi;
        if (w != null) {
          final sec = w.security.toUpperCase();
          if (sec == 'NOPASS' || sec.isEmpty) {
            out.add('This network has no password. Others nearby may be able to see what you send, so avoid logging in to important accounts.');
          } else if (sec == 'WEP') {
            out.add('This network uses WEP, an outdated protection that is easy to break. Treat it like an open network.');
          }
        }
      case ScanKind.contact:
        for (final raw in c.contact?.urls ?? const <String>[]) {
          final uri = _uriFor(raw);
          if (uri == null) continue;
          final a = LinkSafety.assess(uri);
          if (a.level != LinkLevel.none) {
            out.add('The website in this contact card (${uri.host}) has a red flag: ${a.reasons.first}');
          }
        }
      default:
        break;
    }
    return out;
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
