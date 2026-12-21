import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/models/family/household_trip.dart';

/// The days picked in the trip sheet (hushållet del 5b): one contiguous range
/// over the weeks the sheet shows, first tap = first day, second tap = last
/// day, a third tap starts over. Days before today cannot be picked, and the
/// range stays within [HouseholdTrip.maxDays].
class TripRangeSelection extends ChangeNotifier {
  TripRangeSelection({HouseholdTrip? existing})
    : today = _day(clock.now()),
      _start = existing?.from,
      _end = existing?.to {
    final current = _monday(today);
    final first = _start == null ? current : _monday(_start!);
    _shownWeek = first.isBefore(current) ? current : first;
  }

  final DateTime today;
  late DateTime _shownWeek;
  DateTime? _start;
  DateTime? _end;
  bool _touched = false;

  DateTime get shownWeek => _shownWeek;
  DateTime? get start => _start;
  DateTime? get end => _end;

  /// Whether the user has picked a day, so a trip read later must not
  /// overwrite what they are doing.
  bool get touched => _touched;

  bool get complete => _start != null && _end != null;
  bool get canGoBack => _shownWeek.isAfter(_monday(today));

  int get dayCount =>
      complete ? HouseholdTrip.daysBetween(_start!, _end!) + 1 : 0;

  /// The seven days of the shown week.
  List<DateTime> get shownDays => [
    for (var i = 0; i < 7; i++)
      DateTime(_shownWeek.year, _shownWeek.month, _shownWeek.day + i),
  ];

  /// Shown when the range has reached the longest trip, or while the last
  /// day is awaited and the shown week holds days beyond the limit.
  bool get limitNote {
    final start = _start;
    if (start == null) return false;
    if (_end != null) return dayCount >= HouseholdTrip.maxDays;
    return shownDays.any((d) => _beyondLimit(d, start));
  }

  bool isSelectable(DateTime day) {
    if (day.isBefore(today)) return false;
    final start = _start;
    if (start != null && _end == null && !day.isBefore(start)) {
      return !_beyondLimit(day, start);
    }
    return true;
  }

  bool isSelected(DateTime day) {
    final start = _start;
    if (start == null) return false;
    final end = _end ?? start;
    return !day.isBefore(start) && !day.isAfter(end);
  }

  bool isFirst(DateTime day) => _start != null && day == _start;
  bool isLast(DateTime day) => _end != null && day == _end;

  void tap(DateTime raw) {
    final day = _day(raw);
    if (!isSelectable(day)) return;
    _touched = true;
    final start = _start;
    if (start == null || _end != null || day.isBefore(start)) {
      _start = day;
      _end = null;
    } else {
      _end = day;
    }
    notifyListeners();
  }

  void showWeek(int offsetWeeks) {
    final next = DateTime(
      _shownWeek.year,
      _shownWeek.month,
      _shownWeek.day + 7 * offsetWeeks,
    );
    if (next.isBefore(_monday(today))) return;
    _shownWeek = next;
    notifyListeners();
  }

  /// Adopts a trip read from the server, unless the user already picked.
  void adopt(HouseholdTrip? trip) {
    if (_touched) return;
    _start = trip?.from;
    _end = trip?.to;
    if (trip != null) {
      final first = _monday(trip.from);
      final current = _monday(today);
      _shownWeek = first.isBefore(current) ? current : first;
    }
    notifyListeners();
  }

  static bool _beyondLimit(DateTime day, DateTime start) =>
      HouseholdTrip.daysBetween(start, day) >= HouseholdTrip.maxDays;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  // Calendar arithmetic, so a clock change never moves a Monday to 23:00.
  static DateTime _monday(DateTime t) =>
      DateTime(t.year, t.month, t.day - (t.weekday - DateTime.monday));
}
