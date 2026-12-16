import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/services/online_link_check.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what is sent', () {
    test('only scheme, host and path are kept', () {
      expect(
        OnlineLinkCheck.addressToCheck(
            Uri.parse('https://user:pw@Shop.Example.com:8443/pay/now?token=abc#frag')),
        'https://shop.example.com/pay/now',
      );
    });

    test('a bare host has no path', () {
      expect(OnlineLinkCheck.addressToCheck(Uri.parse('http://example.com')), 'http://example.com');
    });

    test('links that are not web links are never sent', () {
      expect(OnlineLinkCheck.addressToCheck(Uri.parse('mailto:a@b.example')), isNull);
      expect(OnlineLinkCheck.addressToCheck(Uri.parse('tel:+123')), isNull);
      expect(OnlineLinkCheck.addressToCheck(Uri.parse('ftp://example.com/x')), isNull);
    });

    test('the request asks for all three threat lists and carries the key', () {
      final uri = OnlineLinkCheck.requestFor('https://example.com/', 'KEY1');
      expect(uri.host, 'webrisk.googleapis.com');
      expect(uri.path, '/v1/uris:search');
      expect(uri.queryParametersAll['threatTypes'],
          ['MALWARE', 'SOCIAL_ENGINEERING', 'UNWANTED_SOFTWARE']);
      expect(uri.queryParameters['uri'], 'https://example.com/');
      expect(uri.queryParameters['key'], 'KEY1');
    });
  });

  group('reading the answer', () {
    test('an empty answer means the site is on no list', () {
      expect(OnlineLinkCheck.parse(200, '{}').verdict, OnlineVerdict.clear);
    });

    test('a threat answer is flagged, with its types', () {
      final r = OnlineLinkCheck.parse(
          200, '{"threat":{"threatTypes":["SOCIAL_ENGINEERING"],"expireTime":"2026-12-15T10:00:00Z"}}');
      expect(r.verdict, OnlineVerdict.flagged);
      expect(r.threats, ['SOCIAL_ENGINEERING']);
    });

    test('errors and nonsense are unavailable, never clear', () {
      expect(OnlineLinkCheck.parse(403, '{}').verdict, OnlineVerdict.unavailable);
      expect(OnlineLinkCheck.parse(500, '').verdict, OnlineVerdict.unavailable);
      expect(OnlineLinkCheck.parse(200, 'not json').verdict, OnlineVerdict.unavailable);
      expect(OnlineLinkCheck.parse(200, '[1,2]').verdict, OnlineVerdict.unavailable);
    });
  });

  group('daily limit', () {
    final now = DateTime(2026, 12, 15, 9);

    test('allowed below the limit, blocked at it', () {
      expect(OnlineLinkCheck.allowedToday(savedDay: '2026-12-15', savedCount: 99, now: now), isTrue);
      expect(OnlineLinkCheck.allowedToday(savedDay: '2026-12-15', savedCount: 100, now: now), isFalse);
    });

    test('a new day starts again', () {
      expect(OnlineLinkCheck.allowedToday(savedDay: '2026-12-14', savedCount: 500, now: now), isTrue);
    });
  });

  group('check()', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      OnlineLinkCheck.clearCache();
    });

    test('no key means unavailable and no request', () async {
      var calls = 0;
      final r = await OnlineLinkCheck.check(
        Uri.parse('https://example.com/'),
        key: '',
        get: (_, __) async {
          calls++;
          return (status: 200, body: '{}');
        },
      );
      expect(r.verdict, OnlineVerdict.unavailable);
      expect(calls, 0);
    });

    test('a flagged site is reported, and the query is not sent', () async {
      Uri? sent;
      final r = await OnlineLinkCheck.check(
        Uri.parse('https://bad.example/login?session=SECRET'),
        key: 'K',
        get: (uri, _) async {
          sent = uri;
          return (status: 200, body: '{"threat":{"threatTypes":["MALWARE"]}}');
        },
      );
      expect(r.verdict, OnlineVerdict.flagged);
      expect(sent!.queryParameters['uri'], 'https://bad.example/login');
      expect(sent.toString(), isNot(contains('SECRET')));
    });

    test('a repeat within ten minutes comes from the cache', () async {
      var calls = 0;
      Future<({int status, String body})> fake(Uri _, Map<String, String> __) async {
        calls++;
        return (status: 200, body: '{}');
      }

      final t = DateTime(2026, 12, 15, 9);
      final link = Uri.parse('https://example.com/a');
      await OnlineLinkCheck.check(link, key: 'K', get: fake, now: t);
      final again = await OnlineLinkCheck.check(link, key: 'K', get: fake, now: t.add(const Duration(minutes: 5)));
      expect(again.verdict, OnlineVerdict.clear);
      expect(calls, 1);
      await OnlineLinkCheck.check(link, key: 'K', get: fake, now: t.add(const Duration(minutes: 11)));
      expect(calls, 2);
    });

    test('a network error is unavailable and is not cached', () async {
      var calls = 0;
      Future<({int status, String body})> broken(Uri _, Map<String, String> __) async {
        calls++;
        throw Exception('offline');
      }

      final link = Uri.parse('https://example.com/b');
      expect((await OnlineLinkCheck.check(link, key: 'K', get: broken)).verdict, OnlineVerdict.unavailable);
      expect((await OnlineLinkCheck.check(link, key: 'K', get: broken)).verdict, OnlineVerdict.unavailable);
      expect(calls, 2);
    });

    test('stops asking once the daily limit is used', () async {
      SharedPreferences.setMockInitialValues({
        'online_check_day_v1': '2026-12-15',
        'online_check_count_v1': OnlineLinkCheck.dailyLimit,
      });
      var calls = 0;
      final r = await OnlineLinkCheck.check(
        Uri.parse('https://example.com/c'),
        key: 'K',
        now: DateTime(2026, 12, 15, 20),
        get: (_, __) async {
          calls++;
          return (status: 200, body: '{}');
        },
      );
      expect(r.verdict, OnlineVerdict.unavailable);
      expect(calls, 0);
    });
  });
}
