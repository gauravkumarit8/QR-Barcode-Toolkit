import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/contact_card.dart';
import 'package:qr_barcode_toolkit/utils/event_payload.dart';
import 'package:qr_barcode_toolkit/utils/scan_content.dart';

void main() {
  final start = DateTime.utc(2026, 12, 21, 9, 30);
  final end = DateTime.utc(2026, 12, 21, 11);

  group('timed events', () {
    test('are written in UTC with the fields in order', () {
      final text = EventPayload.build(
        title: 'Team lunch',
        start: start,
        end: end,
        allDay: false,
        location: 'Cafe Roma',
      );
      expect(
        text.split('\r\n'),
        [
          'BEGIN:VEVENT',
          'SUMMARY:Team lunch',
          'DTSTART:20261221T093000Z',
          'DTEND:20261221T110000Z',
          'LOCATION:Cafe Roma',
          'END:VEVENT',
        ],
      );
    });

    test('empty location and description are left out', () {
      final text = EventPayload.build(title: 'X', start: start, end: end, allDay: false);
      expect(text, isNot(contains('LOCATION')));
      expect(text, isNot(contains('DESCRIPTION')));
    });

    test('a local time is converted to UTC', () {
      final local = DateTime(2026, 12, 21, 9, 30);
      final text = EventPayload.build(title: 'X', start: local, end: local.add(const Duration(hours: 1)), allDay: false);
      final utc = local.toUtc();
      final two = (int n) => n.toString().padLeft(2, '0');
      expect(text, contains('DTSTART:${utc.year}${two(utc.month)}${two(utc.day)}T${two(utc.hour)}${two(utc.minute)}00Z'));
    });
  });

  group('all-day events', () {
    test('use dates only, and the end date is the day after the last day', () {
      final text = EventPayload.build(
        title: 'Holiday',
        start: DateTime(2026, 12, 24),
        end: DateTime(2026, 12, 26),
        allDay: true,
      );
      expect(text, contains('DTSTART;VALUE=DATE:20261224'));
      expect(text, contains('DTEND;VALUE=DATE:20261227'));
    });

    test('a one-day event ends the next day, across a month end', () {
      final text = EventPayload.build(
        title: 'New Year',
        start: DateTime(2026, 12, 31),
        end: DateTime(2026, 12, 31),
        allDay: true,
      );
      expect(text, contains('DTEND;VALUE=DATE:20270101'));
    });
  });

  group('checks', () {
    test('no title means no code', () {
      expect(EventPayload.build(title: '  ', start: start, end: end, allDay: false), '');
    });

    test('an end that is not after the start is an error and gives no code', () {
      expect(EventPayload.endError(start: start, end: start, allDay: false), 'gen.errEventEnd');
      expect(EventPayload.endError(start: end, end: start, allDay: false), 'gen.errEventEnd');
      expect(EventPayload.build(title: 'X', start: end, end: start, allDay: false), '');
    });

    test('all-day events may start and end on the same day', () {
      final day = DateTime(2026, 12, 24, 15);
      expect(EventPayload.endError(start: day, end: DateTime(2026, 12, 24, 8), allDay: true), isNull);
      expect(EventPayload.endError(start: day, end: DateTime(2026, 12, 23), allDay: true), 'gen.errEventEnd');
    });
  });

  group('round trip through the scanner', () {
    test('a timed event reads back the same', () {
      final text = EventPayload.build(
        title: 'Review; budget, plans',
        start: start,
        end: end,
        allDay: false,
        location: 'Room 4, Block B',
        description: 'Bring laptop\nand notes',
      );
      expect(ScanContent.parse(text).kind, ScanKind.event);
      final info = EventInfo.parse(text)!;
      expect(info.title, 'Review; budget, plans');
      expect(info.location, 'Room 4, Block B');
      expect(info.description, 'Bring laptop\nand notes');
      expect(info.allDay, isFalse);
      expect(info.start.isAtSameMomentAs(start), isTrue);
      expect(info.end!.isAtSameMomentAs(end), isTrue);
    });

    test('an all-day event reads back as all day', () {
      final text = EventPayload.build(
        title: 'Holiday',
        start: DateTime(2026, 12, 24),
        end: DateTime(2026, 12, 24),
        allDay: true,
      );
      final info = EventInfo.parse(text)!;
      expect(info.allDay, isTrue);
      expect(info.start, DateTime(2026, 12, 24));
    });
  });
}
