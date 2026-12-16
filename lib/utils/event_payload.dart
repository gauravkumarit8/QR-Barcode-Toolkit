/// Builds the text of a calendar-event QR code (an iCalendar VEVENT), which
/// phone cameras and calendar apps offer to add to the calendar.
///
/// - Timed events are written in UTC ("...Z"), so the event lands on the same
///   moment for everyone who scans it, whatever their time zone.
/// - All-day events are written as dates only. In iCalendar the end date of
///   an all-day event is exclusive, so the day after the last day is written.
class EventPayload {
  /// A translation key when the end is not after the start, otherwise null.
  /// All-day events may start and end on the same day.
  static String? endError({
    required DateTime start,
    required DateTime end,
    required bool allDay,
  }) {
    if (allDay) {
      final s = DateTime(start.year, start.month, start.day);
      final e = DateTime(end.year, end.month, end.day);
      return e.isBefore(s) ? 'gen.errEventEnd' : null;
    }
    return end.isAfter(start) ? null : 'gen.errEventEnd';
  }

  /// The VEVENT text, or '' while there is no title or the dates are wrong
  /// (the app then shows no code yet).
  static String build({
    required String title,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    String location = '',
    String description = '',
  }) {
    final name = title.trim();
    if (name.isEmpty) return '';
    if (endError(start: start, end: end, allDay: allDay) != null) return '';

    final place = location.trim();
    final notes = description.trim();
    final lines = <String>[
      'BEGIN:VEVENT',
      'SUMMARY:${_escape(name)}',
      if (allDay) ...[
        'DTSTART;VALUE=DATE:${_date(start)}',
        'DTEND;VALUE=DATE:${_date(DateTime(end.year, end.month, end.day + 1))}',
      ] else ...[
        'DTSTART:${_utc(start)}',
        'DTEND:${_utc(end)}',
      ],
      if (place.isNotEmpty) 'LOCATION:${_escape(place)}',
      if (notes.isNotEmpty) 'DESCRIPTION:${_escape(notes)}',
      'END:VEVENT',
    ];
    return lines.join('\r\n');
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}${_two(d.month)}${_two(d.day)}';

  static String _utc(DateTime d) {
    final u = d.toUtc();
    return '${_date(u)}T${_two(u.hour)}${_two(u.minute)}00Z';
  }

  /// iCalendar text escaping: backslash, semicolon, comma and line breaks.
  static String _escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r\n', r'\n')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\n');
}
