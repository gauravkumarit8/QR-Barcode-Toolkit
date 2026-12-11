import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/services/history_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 1, 12);

  group('limitBannerVisible', () {
    test('never for Pro', () {
      expect(HistoryService.limitBannerVisible(isPro: true, count: 500, now: now), isFalse);
    });

    test('only once the history is nearly full', () {
      expect(
        HistoryService.limitBannerVisible(
          isPro: false,
          count: HistoryService.freeWarnAt - 1,
          now: now,
        ),
        isFalse,
      );
      expect(
        HistoryService.limitBannerVisible(
          isPro: false,
          count: HistoryService.freeWarnAt,
          now: now,
        ),
        isTrue,
      );
      expect(
        HistoryService.limitBannerVisible(
          isPro: false,
          count: HistoryService.freeTierLimit,
          now: now,
        ),
        isTrue,
      );
    });

    test('hidden while snoozed, back when the snooze ends', () {
      final until = now.add(const Duration(days: 14));
      expect(
        HistoryService.limitBannerVisible(isPro: false, count: 45, now: now, hiddenUntil: until),
        isFalse,
      );
      expect(
        HistoryService.limitBannerVisible(isPro: false, count: 45, now: until, hiddenUntil: until),
        isTrue,
      );
      expect(
        HistoryService.limitBannerVisible(
          isPro: false,
          count: 45,
          now: until.add(const Duration(days: 1)),
          hiddenUntil: until,
        ),
        isTrue,
      );
    });

    test('the warning comes before the history is full', () {
      expect(HistoryService.freeWarnAt, lessThan(HistoryService.freeTierLimit));
    });
  });

  group('snooze storage', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('nothing saved gives null', () async {
      expect(await HistoryService().loadLimitBannerSnooze(), isNull);
    });

    test('a saved snooze lasts the set number of days', () async {
      final service = HistoryService();
      await service.snoozeLimitBanner(now);
      final until = await service.loadLimitBannerSnooze();
      expect(until, isNotNull);
      expect(until!.difference(now), HistoryService.limitBannerSnooze);
    });
  });
}
