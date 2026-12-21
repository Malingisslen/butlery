// A member's own trip (hushållet del 5b): the stored shape the rules accept
// and the day arithmetic the overlay and the device copy rely on.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

void main() {
  HouseholdTrip trip(DateTime from, DateTime to) =>
      HouseholdTrip(uid: 'alice', from: from, to: to);

  group('serialisation', () {
    test('writes exactly uid, from, to and a server updatedAt', () {
      final data = trip(
        DateTime(2026, 12, 22, 15, 30),
        DateTime(2027, 1, 3),
      ).toFirestore();

      expect(data.keys.toSet(), {'uid', 'from', 'to', 'updatedAt'});
      expect(data['uid'], 'alice');
      // The time of day is dropped: the rules read calendar days.
      expect(data['from'], '2026-12-22');
      expect(data['to'], '2027-01-03');
      expect(data['updatedAt'], FieldValue.serverTimestamp());
    });

    test('reads back what it wrote, as local days', () {
      final read = HouseholdTrip.fromFirestore('alice', {
        'uid': 'alice',
        'from': '2026-03-28',
        'to': '2026-04-02',
        'updatedAt': Timestamp.fromDate(DateTime(2026, 3, 1)),
      });

      expect(read.uid, 'alice');
      expect(read.from, DateTime(2026, 3, 28));
      expect(read.to, DateTime(2026, 4, 2));
    });

    test('a day that does not exist, or another format, is refused', () {
      expect(
        () => HouseholdTrip.fromFirestore('alice', {
          'from': '2026-02-30',
          'to': '2026-03-02',
        }),
        throwsFormatException,
      );
      expect(
        () => HouseholdTrip.fromFirestore('alice', {
          'from': '2026-3-1',
          'to': '2026-03-02',
        }),
        throwsFormatException,
      );
      expect(
        () => HouseholdTrip.fromFirestore('alice', {'from': '2026-03-01'}),
        throwsFormatException,
      );
    });
  });

  group('covers', () {
    final t = trip(DateTime(2026, 12, 22), DateTime(2026, 12, 24));

    test('both ends are days away, whatever the time of day', () {
      expect(t.covers(DateTime(2026, 12, 22)), isTrue);
      expect(t.covers(DateTime(2026, 12, 24, 23, 59)), isTrue);
    });

    test('the day before and the day after are not', () {
      expect(t.covers(DateTime(2026, 12, 21, 23, 59)), isFalse);
      expect(t.covers(DateTime(2026, 12, 25)), isFalse);
    });
  });

  group('daysInWeek', () {
    // Mondays: 2026-12-21 and 2026-12-28.
    final across = trip(DateTime(2026, 12, 26), DateTime(2026, 12, 29));

    test('a trip over the week change touches the end of one week', () {
      expect(across.daysInWeek(DateTime(2026, 12, 21)), {
        DayOfWeek.sat,
        DayOfWeek.sun,
      });
    });

    test('and the start of the next', () {
      expect(across.daysInWeek(DateTime(2026, 12, 28)), {
        DayOfWeek.mon,
        DayOfWeek.tue,
      });
    });

    test('a week the trip does not reach gets no day', () {
      expect(across.daysInWeek(DateTime(2027, 1, 4)), isEmpty);
      expect(across.daysInWeek(DateTime(2026, 12, 14)), isEmpty);
    });

    test('a week with a daylight-saving change still counts calendar days', () {
      // Sweden moves its clocks on Sunday 2026-03-29.
      final t = trip(DateTime(2026, 3, 29), DateTime(2026, 3, 30));
      expect(t.daysInWeek(DateTime(2026, 3, 23)), {DayOfWeek.sun});
      expect(t.daysInWeek(DateTime(2026, 3, 30)), {DayOfWeek.mon});
    });
  });

  group('endedBefore', () {
    final t = trip(DateTime(2026, 12, 20), DateTime(2026, 12, 22));

    test('a trip that ended yesterday has not ended for the app yet', () {
      expect(t.endedBefore(DateTime(2026, 12, 23, 8)), isFalse);
    });

    test('one that ended the day before yesterday has', () {
      expect(t.endedBefore(DateTime(2026, 12, 24)), isTrue);
    });

    test('an ongoing or coming trip has not', () {
      expect(t.endedBefore(DateTime(2026, 12, 21)), isFalse);
      expect(t.endedBefore(DateTime(2026, 12, 1)), isFalse);
    });
  });

  group('isValidRange', () {
    test('one day, and 28 days counting both ends, are allowed', () {
      expect(HouseholdTrip.maxDays, 28);
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 12, 22),
          DateTime(2026, 12, 22),
        ),
        isTrue,
      );
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 28),
        ),
        isTrue,
      );
    });

    test('29 days and an end before the start are not', () {
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 29),
        ),
        isFalse,
      );
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 12, 2),
          DateTime(2026, 12, 1),
        ),
        isFalse,
      );
    });

    test('a daylight-saving change does not shorten or stretch the count', () {
      // 2026-03-29 is 23 hours long in Sweden.
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 3, 15),
          DateTime(2026, 4, 11),
        ),
        isTrue,
      );
      expect(
        HouseholdTrip.isValidRange(
          DateTime(2026, 3, 15),
          DateTime(2026, 4, 12),
        ),
        isFalse,
      );
    });
  });
}
