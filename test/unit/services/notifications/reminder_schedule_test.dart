import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/services/notifications/reminder_schedule.dart';

void main() {
  late tz.Location stockholm;

  setUpAll(() {
    tz_data.initializeTimeZones();
    stockholm = tz.getLocation('Europe/Stockholm');
  });

  String key(DateTime d) => PlanningReminderSchedule.dateKey(d);

  List<PlanningReminderSlot> sundays(DateTime now, {int weeks = 4}) =>
      PlanningReminderSchedule.times(
        now: now,
        weekday: DateTime.sunday,
        hour: 18,
        minute: 0,
        weeks: weeks,
        location: stockholm,
      );

  group('times', () {
    test('gives the next four Sundays and the Monday each one plans', () {
      // Wednesday 2026-12-16.
      final slots = sundays(tz.TZDateTime(stockholm, 2026, 12, 16, 9));

      expect(slots, hasLength(4));
      expect(slots.map((s) => key(s.fireAt)), [
        '2026-12-20',
        '2026-12-27',
        '2027-01-03',
        '2027-01-10',
      ]);
      expect(slots.map((s) => key(s.plannedWeek)), [
        '2026-12-21',
        '2026-12-28',
        '2027-01-04',
        '2027-01-11',
      ]);
      for (final slot in slots) {
        expect(slot.fireAt.hour, 18);
        expect(slot.plannedWeek.weekday, DateTime.monday);
      }
    });

    test('skips a moment that has already passed', () {
      // Sunday 2026-12-20, 19:00: this week's 18:00 is gone.
      final slots = sundays(tz.TZDateTime(stockholm, 2026, 12, 20, 19));

      expect(key(slots.first.fireAt), '2026-12-27');
      expect(slots, hasLength(4));
    });

    test('keeps a moment later the same day', () {
      final slots = sundays(tz.TZDateTime(stockholm, 2026, 12, 20, 17, 59));

      expect(key(slots.first.fireAt), '2026-12-20');
      expect(key(slots.first.plannedWeek), '2026-12-21');
    });

    test('a Monday reminder plans the Monday a week later', () {
      final slots = PlanningReminderSchedule.times(
        now: tz.TZDateTime(stockholm, 2026, 12, 14, 7),
        weekday: DateTime.monday,
        hour: 8,
        minute: 30,
        location: stockholm,
      );

      expect(key(slots.first.fireAt), '2026-12-14');
      expect(key(slots.first.plannedWeek), '2026-12-21');
    });

    test('honours a custom number of weeks', () {
      expect(
        sundays(tz.TZDateTime(stockholm, 2026, 12, 16), weeks: 2),
        hasLength(2),
      );
    });

    test('keeps 18:00 wall-clock time across the spring change', () {
      // Sunday 2027-03-28 is the day clocks go forward in Sweden.
      final slots = sundays(tz.TZDateTime(stockholm, 2027, 3, 24, 9));

      expect(key(slots[0].fireAt), '2027-03-28');
      expect(slots[0].fireAt.hour, 18);
      expect(slots[0].fireAt.timeZoneOffset, const Duration(hours: 2));
      expect(slots[1].fireAt.hour, 18);
      // 18:00 CEST is 16:00 UTC; the week before it was 17:00 UTC.
      expect(slots[0].fireAt.toUtc().hour, 16);
      final before = sundays(tz.TZDateTime(stockholm, 2027, 3, 18, 9)).first;
      expect(key(before.fireAt), '2027-03-21');
      expect(before.fireAt.toUtc().hour, 17);
    });

    test('keeps 18:00 wall-clock time across the autumn change', () {
      // Sunday 2026-10-25 is the day clocks go back.
      final slots = sundays(tz.TZDateTime(stockholm, 2026, 10, 21, 9));

      expect(key(slots[0].fireAt), '2026-10-25');
      expect(slots[0].fireAt.hour, 18);
      expect(slots[0].fireAt.timeZoneOffset, const Duration(hours: 1));
      expect(slots[0].fireAt.toUtc().hour, 17);
      expect(slots[1].fireAt.hour, 18);
      expect(slots[1].fireAt.toUtc().hour, 17);
      final before = sundays(tz.TZDateTime(stockholm, 2026, 10, 15, 9)).first;
      expect(before.fireAt.toUtc().hour, 16);
    });

    test('plans the right Monday across the year end', () {
      final slots = sundays(tz.TZDateTime(stockholm, 2026, 12, 29, 9));

      expect(key(slots.first.fireAt), '2027-01-03');
      expect(key(slots.first.plannedWeek), '2027-01-04');
    });

    test('reads a UTC instant in the location, not in UTC', () {
      // 2026-12-20 17:30 UTC is 18:30 in Stockholm, after the 18:00 moment.
      final slots = sundays(DateTime.utc(2026, 12, 20, 17, 30));

      expect(key(slots.first.fireAt), '2026-12-27');
    });
  });

  group('ids and payloads', () {
    test('an id is stable per Monday and differs between weeks', () {
      final a = PlanningReminderSchedule.idFor(DateTime(2026, 12, 21));
      final b = PlanningReminderSchedule.idFor(DateTime(2026, 12, 28));

      expect(PlanningReminderSchedule.idFor(DateTime(2026, 12, 21, 13)), a);
      expect(b, a + 1);
      expect(a, greaterThan(PlanningReminderSchedule.idBase));
      expect(a, lessThan(0x7fffffff));
    });

    test('1970-01-05 is week zero', () {
      expect(
        PlanningReminderSchedule.idFor(DateTime(1970, 1, 5)),
        PlanningReminderSchedule.idBase,
      );
    });

    test('a slot carries its payload and id', () {
      final slot = sundays(tz.TZDateTime(stockholm, 2026, 12, 16)).first;

      expect(slot.payload, 'local:planning:2026-12-21');
      expect(slot.id, PlanningReminderSchedule.idFor(slot.plannedWeek));
    });

    test('weekFromPayload reads a Monday and refuses anything else', () {
      expect(
        PlanningReminderSchedule.weekFromPayload('local:planning:2026-12-21'),
        DateTime(2026, 12, 21),
      );
      for (final bad in [
        'local:planning:2026-12-22', // a Tuesday
        'local:planning:2026-02-30',
        'local:planning:',
        'local:planning:tomorrow',
        'local:other:2026-12-21',
        'planning:2026-12-21',
      ]) {
        expect(
          PlanningReminderSchedule.weekFromPayload(bad),
          isNull,
          reason: bad,
        );
      }
    });
  });

  group('offeredFor', () {
    test('takes the weekday and nearest whole hour', () {
      expect(
        PlanningReminderSchedule.offeredFor(DateTime(2026, 12, 20, 17, 10)),
        (weekday: DateTime.sunday, hour: 17),
      );
      expect(
        PlanningReminderSchedule.offeredFor(DateTime(2026, 12, 20, 17, 40)),
        (weekday: DateTime.sunday, hour: 18),
      );
    });

    test('holds the hour inside waking hours', () {
      expect(
        PlanningReminderSchedule.offeredFor(DateTime(2026, 12, 16, 2, 0)).hour,
        PlanningReminderSchedule.earliestOfferedHour,
      );
      expect(
        PlanningReminderSchedule.offeredFor(
          DateTime(2026, 12, 16, 23, 50),
        ).hour,
        PlanningReminderSchedule.latestOfferedHour,
      );
    });
  });
}
