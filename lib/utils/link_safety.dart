import '../l10n/translations.dart';

/// How worried to be about a link, based on the on-device checks below.
enum LinkLevel { none, caution, danger }

/// One thing worth a second look about a link. [key] is a translation key
/// (see lib/l10n) and [args] fill its placeholders, so the text can be shown
/// in the user's language.
class LinkIssue {
  final String key;
  final Map<String, Object?> args;

  const LinkIssue(this.key, [this.args = const {}]);

  /// The English text (used by tests and logs).
  String get english => Translations.lookup('en', key, args);
}

/// The result of checking one link: an overall level plus every issue,
/// most serious first.
class LinkAssessment {
  final LinkLevel level;
  final List<LinkIssue> issues;

  const LinkAssessment(this.level, this.issues);

  /// The issues as English sentences.
  List<String> get reasons => [for (final i in issues) i.english];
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
    final danger = <LinkIssue>[];
    final caution = <LinkIssue>[];
    final rawIp = _isRawIpHost(host);

    if (rawIp) {
      danger.add(const LinkIssue('link.ip'));
    }
    if (host.startsWith('xn--') || host.contains('.xn--') || host.runes.any((r) => r > 127)) {
      danger.add(const LinkIssue('link.lookalikeChars'));
    }
    if (uri.userInfo.isNotEmpty) {
      // e.g. http://real-bank.com@evil.example — browsers ignore the part
      // before @ as auth info, but many users read it as the domain.
      danger.add(const LinkIssue('link.disguised'));
    }
    if (!rawIp && host.isNotEmpty) {
      _brandChecks(host, danger, caution);
      final parts = _split(host);
      if (parts != null) {
        final tld = parts.suffix.split('.').last;
        if (_scamTlds.contains(tld)) {
          caution.add(LinkIssue('link.scamTld', {'tld': tld}));
        }
        if ('-'.allMatches(parts.sld).length >= 3) {
          caution.add(const LinkIssue('link.hyphens'));
        }
      }
    }
    if (_shortenerHosts.contains(host)) {
      caution.add(const LinkIssue('link.shortener'));
    }
    if (host.split('.').length >= 5) {
      caution.add(const LinkIssue('link.manyParts'));
    }
    if (uri.scheme == 'http') {
      caution.add(const LinkIssue('link.http'));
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

  /// True when the link looks like it belongs to a payment, parking or bill
  /// page. This is only a hint to show the "check the sticker" tip, never a
  /// judgement that the link is bad. Words are matched as whole words (or as
  /// the start of a word for "pay" and "park"), so ordinary links rarely match.
  static bool looksLikePayment(Uri uri) {
    final text = '${uri.host} ${uri.path} ${uri.query}'.toLowerCase();
    final words = text.split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty);
    const exact = {
      'checkout', 'invoice', 'bill', 'fine', 'penalty', 'toll', 'donate',
      'ticket', 'fee', 'charge', 'topup', 'wallet',
    };
    return words.any((w) => w.startsWith('pay') || w.startsWith('park') || exact.contains(w));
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

  static void _brandChecks(String host, List<LinkIssue> danger, List<LinkIssue> caution) {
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
          danger.add(LinkIssue('link.brandCheapTld', {'brand': brand, 'tld': tld}));
          return;
        }
        continue;
      }
      if (subTokens.contains(brand)) {
        danger.add(LinkIssue('link.brandSubdomain', {'brand': brand}));
        return;
      }
      if (sldTokens.any((t) => t != brand && _lookalikes(t).contains(brand))) {
        danger.add(LinkIssue('link.brandLookalike', {'brand': brand}));
        return;
      }
      if (sldTokens.contains(brand)) {
        caution.add(LinkIssue('link.brandInside', {'brand': brand}));
        return;
      }
      if (brand.length >= 6 &&
          sldTokens.any((t) =>
              t != brand && (t.length - brand.length).abs() <= 1 && _oneEditAway(t, brand))) {
        caution.add(LinkIssue('link.brandTypo', {'brand': brand}));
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
