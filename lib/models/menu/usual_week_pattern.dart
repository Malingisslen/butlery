import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Two usual weeks that take turns, seven days each, from [start].
///
/// Counted in whole days from a date and never on week numbers: a year with 53
/// weeks would otherwise give the same week twice in a row. The weekday of
/// [start] is the day they change, from its middag; its lunch still belongs to
/// the week before.
class UsualWeekPattern {
  UsualWeekPattern({
    required DateTime start,
    required this.first,
    required this.second,
  }) : start = DateTime.utc(start.year, start.month, start.day);

  /// A day [first] begins on, as a date (UTC midnight).
  final DateTime start;

  final String first;
  final String second;

  DayOfWeek get changeDay => DayOfWeek.fromDateTime(start);

  bool names(String id) => first == id || second == id;

  /// The id of the week at [slot] on the calendar day of [date]; [flipped]
  /// gives the other one.
  String weekIdAt(DateTime date, MealSlot slot, {bool flipped = false}) {
    // UTC dates, so that a day is always 24 hours.
    var days = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(start).inDays;
    if (slot == MealSlot.lunch) days -= 1;
    final isFirst = (days / 7).floor().isEven;
    return isFirst == flipped ? second : first;
  }

  @override
  bool operator ==(Object other) =>
      other is UsualWeekPattern &&
      other.start == start &&
      other.first == first &&
      other.second == second;

  @override
  int get hashCode => Object.hash(start, first, second);
}
