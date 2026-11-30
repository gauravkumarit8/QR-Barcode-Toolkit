import 'dart:convert';
import '../models/history_item.dart';

/// Turns the history into a block of text and back, so it can be saved or sent
/// to yourself without any account, file picker or server.
class HistoryBackup {
  static const marker = 'qr-toolkit-history-backup';
  static const version = 1;

  /// A backup is shared as plain text, and very large texts can fail to pass
  /// through Android's share sheet, so only the newest items are included.
  static const maxItems = 1500;

  static String encode(List<HistoryItem> items, {DateTime? now}) {
    final newest = [...items]..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return jsonEncode({
      'app': marker,
      'version': version,
      'created': (now ?? DateTime.now()).toIso8601String(),
      'items': [for (final i in newest.take(maxItems)) i.toJson()],
    });
  }

  /// Reads a backup made by [encode]. Throws [FormatException] when the text
  /// is not a backup. Entries that are damaged are skipped.
  static List<HistoryItem> decode(String text) {
    final t = text.trim();
    if (t.isEmpty) throw const FormatException('empty');
    final Object? data;
    try {
      data = jsonDecode(t);
    } catch (_) {
      throw const FormatException('not json');
    }
    if (data is! Map || data['app'] != marker) {
      throw const FormatException('not a backup');
    }
    final list = data['items'];
    if (list is! List) throw const FormatException('no items');

    final out = <HistoryItem>[];
    for (final raw in list) {
      try {
        final item = HistoryItem.fromJson(Map<String, dynamic>.from(raw as Map));
        if (item.value.isEmpty || item.value.length > 4000) continue;
        if (item.type.isEmpty || item.type.length > 20) continue;
        out.add(item);
      } catch (_) {
        // Skip one damaged entry instead of rejecting the whole backup.
      }
    }
    return out;
  }
}
