import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How an online check came out.
enum OnlineVerdict {
  /// The site is not on Google's lists of known unsafe sites.
  clear,

  /// The site is on one of the lists (suspected phishing, malware, ...).
  flagged,

  /// No answer: no key, no connection, a daily limit, or an error.
  unavailable,
}

class OnlineCheckResult {
  final OnlineVerdict verdict;
  final List<String> threats;

  const OnlineCheckResult(this.verdict, [this.threats = const []]);
}

/// One GET request: returns the HTTP status and body.
typedef OnlineGet = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
);

/// Optional check of a scanned link against Google Web Risk.
///
/// - OFF by default; the user turns it on in Settings after reading what is
///   sent. Without a build key ([isConfigured] false) the feature is hidden.
/// - Only `scheme://host/path` is sent: no query, no #fragment and no
///   username/password, because those parts can hold personal tokens. Google
///   also sees the phone's IP address, as with any web request.
/// - Web Risk (not the free Safe Browsing API, which Google limits to
///   non-commercial apps) is used because this app shows ads and sells Pro.
///   Lookups are free up to 100,000 a month; a daily per-device limit and a
///   short cache keep the count down.
/// - A match is shown as "possibly unsafe", never as a certainty, and a miss
///   is never shown as "safe".
class OnlineLinkCheck {
  /// Set at build time: --dart-define=WEB_RISK_API_KEY=...
  static const String apiKey = String.fromEnvironment('WEB_RISK_API_KEY');

  /// Optional, for keys restricted to this Android app:
  /// --dart-define=ANDROID_CERT_SHA1=<signing certificate SHA-1, hex, no colons>
  static const String certSha1 = String.fromEnvironment('ANDROID_CERT_SHA1');

  static const String packageName = 'com.grv.qr_barcode_toolkit';

  static bool get isConfigured => apiKey.isNotEmpty;

  static const int dailyLimit = 100;
  static const Duration cacheFor = Duration(minutes: 10);
  static const Duration timeout = Duration(seconds: 6);

  static const _enabledKey = 'online_link_check_v1';
  static const _dayKey = 'online_check_day_v1';
  static const _countKey = 'online_check_count_v1';

  /// The user's choice in Settings (false until they turn it on).
  static final ValueNotifier<bool> enabled = ValueNotifier(false);

  /// True when a check will actually be made for a scanned link.
  static bool get active => isConfigured && enabled.value;

  static final Map<String, ({DateTime at, OnlineCheckResult result})> _cache = {};

  @visibleForTesting
  static void clearCache() => _cache.clear();

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_enabledKey) ?? false;
    } catch (_) {
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, value);
    } catch (_) {
      // Not saved: the choice only lasts until the app closes.
    }
  }

  /// What would be sent for [link], or null when nothing should be (not a
  /// web link). Everything after the path is left out.
  static String? addressToCheck(Uri link) {
    final scheme = link.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    if (link.host.isEmpty) return null;
    return Uri(scheme: scheme, host: link.host.toLowerCase(), path: link.path).toString();
  }

  /// The Web Risk request for [address].
  static Uri requestFor(String address, String key) =>
      Uri.https('webrisk.googleapis.com', '/v1/uris:search', {
        'threatTypes': ['MALWARE', 'SOCIAL_ENGINEERING', 'UNWANTED_SOFTWARE'],
        'uri': address,
        'key': key,
      });

  /// Reads a Web Risk answer. An empty `{}` means the site is on no list.
  static OnlineCheckResult parse(int status, String body) {
    if (status != 200) return const OnlineCheckResult(OnlineVerdict.unavailable);
    try {
      final data = jsonDecode(body);
      if (data is! Map) return const OnlineCheckResult(OnlineVerdict.unavailable);
      final threat = data['threat'];
      if (threat is Map) {
        final types = threat['threatTypes'];
        if (types is List && types.isNotEmpty) {
          return OnlineCheckResult(OnlineVerdict.flagged, [for (final t in types) '$t']);
        }
      }
      return const OnlineCheckResult(OnlineVerdict.clear);
    } catch (_) {
      return const OnlineCheckResult(OnlineVerdict.unavailable);
    }
  }

  /// Whether another check may be made today, given the saved counter.
  static bool allowedToday({
    required String? savedDay,
    required int savedCount,
    required DateTime now,
    int limit = dailyLimit,
  }) =>
      savedDay != _dayKeyFor(now) || savedCount < limit;

  static String _dayKeyFor(DateTime now) {
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  /// Checks [link]. Never throws: any problem is [OnlineVerdict.unavailable].
  /// [key], [get] and [now] exist so tests can run without a network.
  static Future<OnlineCheckResult> check(
    Uri link, {
    String? key,
    OnlineGet? get,
    DateTime? now,
  }) async {
    const unavailable = OnlineCheckResult(OnlineVerdict.unavailable);
    final useKey = key ?? apiKey;
    final address = addressToCheck(link);
    if (useKey.isEmpty || address == null) return unavailable;
    final time = now ?? DateTime.now();

    final cached = _cache[address];
    if (cached != null && time.difference(cached.at) < cacheFor) return cached.result;

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDay = prefs.getString(_dayKey);
      final savedCount = savedDay == _dayKeyFor(time) ? (prefs.getInt(_countKey) ?? 0) : 0;
      if (!allowedToday(savedDay: savedDay, savedCount: savedCount, now: time)) {
        return unavailable;
      }
      await prefs.setString(_dayKey, _dayKeyFor(time));
      await prefs.setInt(_countKey, savedCount + 1);
    } catch (_) {
      // The counter is only a cost guard; carry on without it.
    }

    try {
      final headers = <String, String>{
        if (certSha1.isNotEmpty) 'X-Android-Package': packageName,
        if (certSha1.isNotEmpty) 'X-Android-Cert': certSha1,
      };
      final response = await (get ?? _defaultGet)(requestFor(address, useKey), headers);
      final result = parse(response.status, response.body);
      if (result.verdict != OnlineVerdict.unavailable) {
        _cache[address] = (at: time, result: result);
      }
      return result;
    } catch (_) {
      return unavailable;
    }
  }

  static Future<({int status, String body})> _defaultGet(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      headers.forEach((name, value) => request.headers.set(name, value));
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      return (status: response.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }
}
