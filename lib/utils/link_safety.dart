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

  /// Names that scammers imitate most often. Only used to spot a site that
  /// borrows one of these names without being that brand's own domain.
  static const _brands = [
    'google', 'gmail', 'youtube', 'facebook', 'instagram', 'whatsapp',
    'microsoft', 'outlook', 'apple', 'icloud', 'amazon', 'paypal', 'netflix',
    'linkedin', 'twitter', 'telegram', 'paytm', 'phonepe', 'bhim', 'flipkart',
    'irctc', 'sbi', 'hdfc', 'icici',
  ];

  /// Endings made of two parts (like co.uk), so the site name is the label
  /// before them.
  static const _twoPartSuffixes = {
    'co.uk', 'org.uk', 'ac.uk', 'gov.uk', 'co.in', 'net.in', 'org.in',
    'gov.in', 'ac.in', 'co.jp', 'com.au', 'net.au', 'org.au', 'com.br',
    'com.mx', 'com.sg', 'co.id', 'co.za', 'com.pk', 'com.bd', 'com.ng',
    'co.nz', 'com.tr', 'com.cn',
  };

  /// Cheap or free endings that scammers lean on. A well-known name on one of
  /// these (paypal.xyz) is a strong sign of a fake.
  static const _cheapTlds = {
    'xyz', 'top', 'tk', 'ml', 'ga', 'cf', 'gq', 'click', 'link', 'buzz',
    'work', 'site', 'online', 'shop', 'club', 'icu', 'vip', 'cyou', 'rest',
    'zip', 'mov',
  };

  /// Endings that are almost only seen in scams on their own.
  static const _scamTlds = {'zip', 'mov', 'tk', 'ml', 'ga', 'cf', 'gq'};

  /// Checks [uri]. Disguises (hidden address tricks, imitated brands) count
  /// as [LinkLevel.danger]; weaker signals (shortened link, plain http, long
  /// address) as [LinkLevel.caution].
  static LinkAssessment assess(Uri uri) {
    final host = uri.host.toLowerCase();
    final danger = <String>[];
    final caution = <String>[];
    final rawIp = _isRawIpHost(host);

    if (rawIp) {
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
    if (!rawIp && host.isNotEmpty) {
      _brandChecks(host, danger, caution);
      final parts = _split(host);
      if (parts != null) {
        final tld = parts.suffix.split('.').last;
        if (_scamTlds.contains(tld)) {
          caution.add("This address ends in '.$tld', an ending that scammers use a lot.");
        }
        if ('-'.allMatches(parts.sld).length >= 3) {
          caution.add('This address has an unusually large number of hyphens, a common sign of a throwaway scam site.');
        }
      }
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

  // ------------------------------------------------------------ brand checks

  /// Splits a host into the site name (the label before the ending), the
  /// ending, and any labels in front of the site name. Null for a one-label
  /// host like "localhost".
  static ({String sld, String suffix, List<String> sub})? _split(String host) {
    final labels = host.split('.').where((l) => l.isNotEmpty).toList();
    if (labels.length < 2) return null;
    final lastTwo = labels.sublist(labels.length - 2).join('.');
    final suffixLength = (_twoPartSuffixes.contains(lastTwo) && labels.length >= 3) ? 2 : 1;
    return (
      sld: labels[labels.length - suffixLength - 1],
      suffix: labels.sublist(labels.length - suffixLength).join('.'),
      sub: labels.sublist(0, labels.length - suffixLength - 1),
    );
  }

  static void _brandChecks(String host, List<String> danger, List<String> caution) {
    final p = _split(host);
    if (p == null) return;
    final sldTokens = p.sld.split('-').where((t) => t.isNotEmpty).toList();
    final subTokens = [
      for (final label in p.sub) ...label.split('-'),
    ].where((t) => t.isNotEmpty).toList();
    final tld = p.suffix.split('.').last;

    for (final brand in _brands) {
      if (p.sld == brand) {
        // The brand's own name. Fine, unless it sits on a cheap ending.
        if (_cheapTlds.contains(tld)) {
          danger.add("This address uses the name '$brand' with an unusual ending (.$tld). The real $brand site is unlikely to use it.");
          return;
        }
        continue;
      }
      if (subTokens.contains(brand)) {
        danger.add("This address contains '$brand' but belongs to a different website. Check the very end of the address.");
        return;
      }
      if (sldTokens.any((t) => t != brand && _lookalikes(t).contains(brand))) {
        danger.add("This web address imitates '$brand' by swapping in look-alike characters.");
        return;
      }
      if (sldTokens.contains(brand)) {
        caution.add("This address uses '$brand' inside a longer name. It may not be the real $brand site.");
        return;
      }
      if (brand.length >= 6 &&
          sldTokens.any((t) =>
              t != brand && (t.length - brand.length).abs() <= 1 && _oneEditAway(t, brand))) {
        caution.add("This address looks like a misspelling of '$brand'.");
        return;
      }
    }
  }

  /// Spellings a word could be read as once look-alike characters are
  /// swapped back (paypa1 -> paypal, g00gle -> google, rnicrosoft -> microsoft).
  static Set<String> _lookalikes(String token) {
    final base = token
        .replaceAll('0', 'o')
        .replaceAll('3', 'e')
        .replaceAll('4', 'a')
        .replaceAll('5', 's')
        .replaceAll('7', 't')
        .replaceAll('vv', 'w');
    final asL = base.replaceAll('1', 'l');
    return {
      asL,
      base.replaceAll('1', 'i'),
      base.replaceAll('rn', 'm'),
      asL.replaceAll('rn', 'm'),
    };
  }

  /// True when [a] and [b] differ by exactly one inserted, removed or
  /// changed letter.
  static bool _oneEditAway(String a, String b) {
    if (a == b) return false;
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0, j = 0, edits = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
        continue;
      }
      if (++edits > 1) return false;
      if (a.length > b.length) {
        i++;
      } else if (a.length < b.length) {
        j++;
      } else {
        i++;
        j++;
      }
    }
    return edits + (a.length - i) + (b.length - j) == 1;
  }
}
