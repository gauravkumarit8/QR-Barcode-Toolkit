/// How worried to be about a link, based on the on-device checks below.
enum LinkLevel { none, caution, danger }

/// The result of checking one link: an overall level plus every reason,
/// most serious first.
class LinkAssessment {
  final LinkLevel level;
  final List<String> reasons;

  const LinkAssessment(this.level, this.reasons);
}

/// Lightweight, on-device heuristics for flagging a scanned link as worth a
/// second look before opening it. This is NOT a real phishing/malware check
/// — a proper one needs an online reputation service (e.g. Google Safe
/// Browsing), which would break the app's offline-first design and add a
/// network dependency + API key to manage. These heuristics catch some of
/// the most common red flags without any network call.
///
/// [LinkLevel.none] means "none of these specific checks fired", never
/// "this link is safe".
class LinkSafety {
  static const _shortenerHosts = {
    'bit.ly', 'tinyurl.com', 't.co', 'goo.gl', 'is.gd', 'ow.ly', 'buff.ly',
    'rebrand.ly', 'cutt.ly', 'shorturl.at', 'rb.gy', 'tiny.cc',
  };

  /// Checks [uri]. Disguises (hidden address tricks) count as [LinkLevel.danger];
  /// weaker signals (shortened link, plain http, long address) as
  /// [LinkLevel.caution].
  static LinkAssessment assess(Uri uri) {
    final host = uri.host.toLowerCase();
    final danger = <String>[];
    final caution = <String>[];

    if (_isRawIpHost(host)) {
      danger.add('This link points directly to an IP address rather than a normal website name.');
    }
    if (host.startsWith('xn--') || host.contains('.xn--') || host.runes.any((r) => r > 127)) {
      danger.add('This web address uses characters that can be made to look like a different, trusted site.');
    }
    if (uri.userInfo.isNotEmpty) {
      // e.g. http://real-bank.com@evil.example — browsers ignore the part
      // before @ as auth info, but many users read it as the domain.
      danger.add('This link is disguised to look like it goes to a different site than it actually does.');
    }
    if (_shortenerHosts.contains(host)) {
      caution.add('This is a shortened link — the real destination is hidden until you open it.');
    }
    if (host.split('.').length >= 5) {
      caution.add('This address has many parts before the site name. Scammers use long addresses to imitate real sites, so check the very end of the address.');
    }
    if (uri.scheme == 'http') {
      caution.add('This link is not encrypted (http), so anything you type on the page could be seen or changed on the way.');
    }

    final level = danger.isNotEmpty
        ? LinkLevel.danger
        : caution.isNotEmpty
            ? LinkLevel.caution
            : LinkLevel.none;
    return LinkAssessment(level, [...danger, ...caution]);
  }

  /// Every reason this link deserves a second look, most serious first.
  /// Empty means none of these specific checks fired — NOT a guarantee that
  /// the link is safe.
  static List<String> reasons(Uri uri) => assess(uri).reasons;

  /// The most serious reason, or null if none fired.
  static String? checkReason(Uri uri) {
    final r = reasons(uri);
    return r.isEmpty ? null : r.first;
  }

  /// Everything after the host (path, query, fragment), shown small under the
  /// host so the part that identifies the site is what the user reads first.
  static String restOf(Uri uri) {
    final b = StringBuffer(uri.path);
    if (uri.hasQuery) b.write('?${uri.query}');
    if (uri.hasFragment) b.write('#${uri.fragment}');
    final s = b.toString();
    return s == '/' ? '' : s;
  }

  static bool _isRawIpHost(String host) {
    final ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
    // Dart returns an IPv6 host without the brackets, e.g. "::1".
    return ipv4.hasMatch(host) || host.contains(':');
  }
}
