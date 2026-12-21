/// A household member's own trip (hushållet del 5b), stored at
/// `households/{hid}/household_away/{uid}`.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// One person's trip in one household: the first and the last day away,
/// both included. Days carry no time of day; they are local calendar days.
class HouseholdTrip {
  /// The longest trip, counting both ends (Malin "Upp till fyra veckor").
  /// `firestore.rules` holds the same bound (`to <= from + 27 days`).
  static const int maxDays = 28;

  static final RegExp _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// The traveller's uid, which is also the document id.
  final String uid;
  final DateTime from;
  final DateTime to;

  HouseholdTrip({
    required this.uid,
    required DateTime from,
    required DateTime to,
  }) : from = _dateOnly(from),
       to = _dateOnly(to);

  /// [id] is the document id. Throws [FormatException] when `from` or `to`
  /// is not a real `YYYY-MM-DD` day.
  factory HouseholdTrip.fromFirestore(String id, Map<String, dynamic> data) =>
      HouseholdTrip(
        uid: SerializationUtils.safeString(data, 'uid', defaultValue: id),
        from: parseDay(SerializationUtils.requiredString(data, 'from')),
        to: parseDay(SerializationUtils.requiredString(data, 'to')),
      );

  /// Exactly the four keys the rules allow (`householdAwayValid`).
  Map<String, dynamic> toFirestore() => {
    'uid': uid,
    'from': formatDay(from),
    'to': formatDay(to),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// Days away, both ends counted.
  int get dayCount => daysBetween(from, to) + 1;

  /// Whether [day] is one of the trip's days.
  bool covers(DateTime day) {
    final d = _dateOnly(day);
    return !d.isBefore(from) && !d.isAfter(to);
  }

  /// The weekdays of the week starting on [weekStart] that the trip covers.
  Set<DayOfWeek> daysInWeek(DateTime weekStart) {
    final start = _dateOnly(weekStart);
    return {
      for (var i = 0; i < DayOfWeek.values.length; i++)
        if (covers(DateTime(start.year, start.month, start.day + i)))
          DayOfWeek.fromDateTime(
            DateTime(start.year, start.month, start.day + i),
          ),
    };
  }

  /// The trip ended before yesterday: the same margin the weekly sweep
  /// deletes on, so a trip counts until the sweep may have taken it.
  bool endedBefore(DateTime today) {
    final t = _dateOnly(today);
    return to.isBefore(DateTime(t.year, t.month, t.day - 1));
  }

  /// Whether [from]–[to] is a trip the rules accept in length and order.
  static bool isValidRange(DateTime from, DateTime to) {
    final days = daysBetween(_dateOnly(from), _dateOnly(to));
    return days >= 0 && days < maxDays;
  }

  /// Whole calendar days from [a] to [b], unaffected by daylight saving.
  static int daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  static String formatDay(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  /// Reads `YYYY-MM-DD` as a local day. Throws [FormatException] on anything
  /// else, a day that does not exist (`2026-02-30`) included.
  static DateTime parseDay(String text) {
    if (!_dayPattern.hasMatch(text)) {
      throw FormatException('Not a YYYY-MM-DD day', text);
    }
    final y = int.parse(text.substring(0, 4));
    final m = int.parse(text.substring(5, 7));
    final d = int.parse(text.substring(8, 10));
    final day = DateTime(y, m, d);
    if (day.year != y || day.month != m || day.day != d) {
      throw FormatException('No such day', text);
    }
    return day;
  }

  static DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  bool operator ==(Object other) =>
      other is HouseholdTrip &&
      other.uid == uid &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(uid, from, to);

  @override
  String toString() =>
      'HouseholdTrip($uid, ${formatDay(from)}–${formatDay(to)})';
}
