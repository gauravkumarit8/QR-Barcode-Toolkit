import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/models/history_item.dart';
import 'package:qr_barcode_toolkit/services/history_service.dart';
import 'package:qr_barcode_toolkit/utils/history_backup.dart';

HistoryItem item(String id, String value, {int minute = 0, bool favorite = false, String note = ''}) =>
    HistoryItem(
      id: id,
      type: 'scan',
      value: value,
      timestamp: DateTime(2026, 11, 30, 10, minute),
      favorite: favorite,
      note: note,
    );

void main() {
  group('HistoryItem notes', () {
    test('a note is saved and read back', () {
      final back = HistoryItem.fromJson(item('1', 'a', note: 'table 4').toJson());
      expect(back.note, 'table 4');
    });

    test('an empty note is left out of the JSON', () {
      expect(item('1', 'a').toJson().containsKey('note'), isFalse);
    });

    test('old entries without a note load with an empty one', () {
      final old = {
        'id': '1',
        'type': 'scan',
        'value': 'a',
        'timestamp': DateTime(2026).toIso8601String(),
        'favorite': true,
      };
      final back = HistoryItem.fromJson(old);
      expect(back.note, '');
      expect(back.favorite, isTrue);
    });

    test('copyWith keeps the note unless it is changed', () {
      final i = item('1', 'a', note: 'keep me');
      expect(i.copyWith(favorite: true).note, 'keep me');
      expect(i.copyWith(note: '').note, '');
    });

    test('scanning the same code again keeps its note and favorite', () {
      final existing = [item('1', 'a', note: 'my note', favorite: true)];
      final result = HistoryService.withAdded(existing, item('2', 'a', minute: 5), isPro: true);
      expect(result, hasLength(1));
      expect(result.single.note, 'my note');
      expect(result.single.favorite, isTrue);
    });
  });

  group('HistoryBackup', () {
    test('round trip keeps value, favorite and note', () {
      final text = HistoryBackup.encode([
        item('1', 'https://example.com', favorite: true, note: 'menu'),
        item('2', 'hello', minute: 3),
      ]);
      final back = HistoryBackup.decode(text);
      expect(back, hasLength(2));
      final first = back.firstWhere((i) => i.value == 'https://example.com');
      expect(first.favorite, isTrue);
      expect(first.note, 'menu');
    });

    test('encode puts the newest first and caps the size', () {
      final many = [for (var i = 0; i < HistoryBackup.maxItems + 20; i++) item('$i', 'v$i', minute: i % 59)];
      final back = HistoryBackup.decode(HistoryBackup.encode(many));
      expect(back, hasLength(HistoryBackup.maxItems));
    });

    test('text that is not a backup is rejected', () {
      expect(() => HistoryBackup.decode(''), throwsFormatException);
      expect(() => HistoryBackup.decode('hello world'), throwsFormatException);
      expect(() => HistoryBackup.decode('{"a":1}'), throwsFormatException);
      expect(() => HistoryBackup.decode('{"app":"qr-toolkit-history-backup"}'), throwsFormatException);
    });

    test('damaged entries are skipped, good ones kept', () {
      final text = jsonEncode({
        'app': HistoryBackup.marker,
        'version': 1,
        'items': [
          item('1', 'good').toJson(),
          {'id': 5},
          'nonsense',
          {...item('2', '').toJson()},
        ],
      });
      final back = HistoryBackup.decode(text);
      expect(back.map((i) => i.value), ['good']);
    });
  });
}
