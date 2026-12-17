import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/models/history_item.dart';
import 'package:qr_barcode_toolkit/services/history_service.dart';
import 'package:qr_barcode_toolkit/utils/history_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';

HistoryItem item(String id, String value, {String tag = '', int minute = 0}) => HistoryItem(
      id: id,
      type: 'scan',
      value: value,
      timestamp: DateTime(2026, 12, 1, 10, minute),
      tag: tag,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HistoryItem labels', () {
    test('a label is saved and read back; an empty one is left out of the JSON', () {
      expect(HistoryItem.fromJson(item('1', 'a', tag: 'Work').toJson()).tag, 'Work');
      expect(item('1', 'a').toJson().containsKey('tag'), isFalse);
    });

    test('items saved before labels existed read back with no label', () {
      final old = {'id': '1', 'type': 'scan', 'value': 'a', 'timestamp': '2026-12-01T10:00:00.000'};
      expect(HistoryItem.fromJson(old).tag, '');
    });

    test('a label is trimmed and cut to the longest allowed', () {
      expect(HistoryItem.cleanTag('  Work  '), 'Work');
      final long = 'x' * 40;
      expect(HistoryItem.cleanTag(long).length, HistoryItem.maxTagLength);
      expect(HistoryItem.fromJson(item('1', 'a', tag: long).toJson()).tag.length, HistoryItem.maxTagLength);
    });

    test('copyWith keeps the label unless a new one is given', () {
      final a = item('1', 'a', tag: 'Work');
      expect(a.copyWith(favorite: true).tag, 'Work');
      expect(a.copyWith(tag: '').tag, '');
    });
  });

  group('labels in the history', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('scanning a code again keeps its label', () {
      final before = [item('1', 'a', tag: 'Shop')];
      final after = HistoryService.withAdded(before, item('2', 'a', minute: 5), isPro: false);
      expect(after.single.tag, 'Shop');
    });

    test('setTag changes and clears a label', () async {
      final service = HistoryService();
      await service.add(item('1', 'a'));
      await service.setTag('1', '  Event ');
      expect((await service.getAll()).single.tag, 'Event');
      await service.setTag('1', '');
      expect((await service.getAll()).single.tag, '');
    });
  });

  group('labels in backups', () {
    test('survive a backup and restore', () {
      final text = HistoryBackup.encode([item('1', 'a', tag: 'Work'), item('2', 'b')]);
      final back = HistoryBackup.decode(text);
      expect(back.firstWhere((i) => i.value == 'a').tag, 'Work');
      expect(back.firstWhere((i) => i.value == 'b').tag, '');
    });

    test('are kept when restore has to give an item a new id', () async {
      SharedPreferences.setMockInitialValues({});
      final service = HistoryService();
      await service.add(item('same-id', 'existing'));
      final result = await service.restore([item('same-id', 'incoming', tag: 'Work')]);
      expect(result.added, 1);
      final all = await service.getAll();
      expect(all.firstWhere((i) => i.value == 'incoming').tag, 'Work');
    });
  });
}
