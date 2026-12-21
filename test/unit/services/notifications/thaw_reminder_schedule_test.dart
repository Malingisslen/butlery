import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';

void main() {
  late tz.Location stockholm;

  setUpAll(() {
    tz_data.initializeTimeZones();
    stockholm = tz.getLocation('Europe/Stockholm');
  });

  ThawCandidate dinner(DateTime day, [String? item = 'köttfärs']) =>
      ThawCandidate(day: day, dishTitle: 'Köttfärssås', freezerItem: item);

  test('fires at 20:00 the evening before the dinner', () {
    final slots = ThawReminderSchedule.slots(
      now: DateTime(2026, 12, 21, 12),
      candidates: [dinner(DateTime(2026, 12, 23))],
      location: stockholm,
    );
    expect(slots, hasLength(1));
    expect(slots.single.fireAt, tz.TZDateTime(stockholm, 2026, 12, 22, 20));
    expect(slots.single.payload, 'local:thaw:2026-12-23');
  });

  test('crosses a month boundary', () {
    final slots = ThawReminderSchedule.slots(
      now: DateTime(2026, 12, 30),
      candidates: [dinner(DateTime(2027, 1, 1))],
      location: stockholm,
    );
    expect(slots.single.fireAt, tz.TZDateTime(stockholm, 2026, 12, 31, 20));
  });

  test('keeps wall-clock time over the spring clock change', () {
    final slots = ThawReminderSchedule.slots(
      now: DateTime(2027, 3, 20),
      candidates: [dinner(DateTime(2027, 3, 29))],
      location: stockholm,
    );
    expect(slots.single.fireAt.hour, 20);
    expect(slots.single.fireAt.day, 28);
  });

  test('leaves out a moment that has passed', () {
    final slots = ThawReminderSchedule.slots(
      now: DateTime(2026, 12, 22, 21),
      candidates: [dinner(DateTime(2026, 12, 23))],
      location: stockholm,
    );
    expect(slots, isEmpty);
  });

  test('one slot per dinner day, the first wins, ordered by time', () {
    final slots = ThawReminderSchedule.slots(
      now: DateTime(2026, 12, 21),
      candidates: [
        dinner(DateTime(2026, 12, 25)),
        dinner(DateTime(2026, 12, 23), 'laxfilé'),
        dinner(DateTime(2026, 12, 23), 'räkor'),
      ],
      location: stockholm,
    );
    expect(slots.map((s) => s.freezerItem), ['laxfilé', 'köttfärs']);
  });

  test('ids never meet the planning reminder ids', () {
    final id = ThawReminderSchedule.idFor(DateTime(2026, 12, 23));
    expect(id, greaterThan(ThawReminderSchedule.idBase));
    expect(id - ThawReminderSchedule.idBase, lessThan(100000));
  });
}
