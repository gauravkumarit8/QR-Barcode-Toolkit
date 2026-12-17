class HistoryItem {
  final String id;
  final String type; // e.g. 'scan' or 'generate'
  final String value;
  final DateTime timestamp;
  final bool favorite;

  /// A short note the user added (for example "table 4 menu"). Empty if none.
  final String note;

  /// One short label the user gave the item (for example "Work"). Empty if
  /// none. Items with the same label can be shown together in the History tab.
  final String tag;

  /// Longest label kept; longer text (from a backup, say) is cut to this.
  static const maxTagLength = 24;

  HistoryItem({
    required this.id,
    required this.type,
    required this.value,
    required this.timestamp,
    this.favorite = false,
    this.note = '',
    this.tag = '',
  });

  HistoryItem copyWith({bool? favorite, String? note, String? tag}) => HistoryItem(
        id: id,
        type: type,
        value: value,
        timestamp: timestamp,
        favorite: favorite ?? this.favorite,
        note: note ?? this.note,
        tag: tag ?? this.tag,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'value': value,
        'timestamp': timestamp.toIso8601String(),
        'favorite': favorite,
        if (note.isNotEmpty) 'note': note,
        if (tag.isNotEmpty) 'tag': tag,
      };

  // 'favorite', 'note' and 'tag' default for items saved before those fields
  // existed, so old history entries deserialize cleanly instead of crashing.
  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
        id: json['id'] as String,
        type: json['type'] as String,
        value: json['value'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        favorite: json['favorite'] as bool? ?? false,
        note: json['note'] as String? ?? '',
        tag: cleanTag(json['tag'] as String? ?? ''),
      );

  /// Trims a label and cuts it to [maxTagLength] characters.
  static String cleanTag(String raw) {
    final t = raw.trim();
    return t.length > maxTagLength ? t.substring(0, maxTagLength).trimRight() : t;
  }
}
