class HistoryItem {
  final String id;
  final String type; // e.g. 'scan' or 'generate'
  final String value;
  final DateTime timestamp;
  final bool favorite;

  /// A short note the user added (for example "table 4 menu"). Empty if none.
  final String note;

  HistoryItem({
    required this.id,
    required this.type,
    required this.value,
    required this.timestamp,
    this.favorite = false,
    this.note = '',
  });

  HistoryItem copyWith({bool? favorite, String? note}) => HistoryItem(
        id: id,
        type: type,
        value: value,
        timestamp: timestamp,
        favorite: favorite ?? this.favorite,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'value': value,
        'timestamp': timestamp.toIso8601String(),
        'favorite': favorite,
        if (note.isNotEmpty) 'note': note,
      };

  // 'favorite' and 'note' default for items saved before those fields
  // existed, so old history entries deserialize cleanly instead of crashing.
  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
        id: json['id'] as String,
        type: json['type'] as String,
        value: json['value'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        favorite: json['favorite'] as bool? ?? false,
        note: json['note'] as String? ?? '',
      );
}
