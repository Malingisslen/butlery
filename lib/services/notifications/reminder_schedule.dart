import 'package:timezone/timezone.dart' as tz;

/// One planning reminder: when it fires and which week it asks the user to
/// plan.
class PlanningReminderSlot {
  const PlanningReminderSlot({required this.fireAt, required this.plannedWeek});

  final tz.TZDateTime fireAt;

  /// The Monday (midnight, local) of the week the reminder is about.
  final tz.TZDateTime plannedWeek;

  String get payload => PlanningReminderSchedule.payloadFor(plannedWeek);

  int get id => PlanningReminderSchedule.idFor(plannedWeek);
}

/// Pure schedule rules for the "planera veckan" reminder.
class PlanningReminderSchedule {
  const PlanningReminderSchedule._();

  static const String payloadPrefix = 'local:planning:';

  /// Ids live in their own range so a cancel can never touch another feature's
  /// notification, whatever the timer or FCM plugins hand out.
  static const int idBase = 7000000;

  /// How many reminders are queued ahead. A user who stops opening the app
  /// stops being reminded after this many weeks.
  static const int weeksAhead = 4;

  /// Earliest and latest whole hour offered as a default, so a plan made at
  /// 02:00 does not offer a reminder in the middle of the night.
  static const int earliestOfferedHour = 8;
  static const int latestOfferedHour = 20;

  static String dateKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  static String payloadFor(DateTime weekMonday) =>
      '$payloadPrefix${dateKey(weekMonday)}';

  /// The Monday named by [payload], or null when it is not a planning
  /// payload or the date does not parse.
  static DateTime? weekFromPayload(String payload) {
    if (!payload.startsWith(payloadPrefix)) return null;
    final raw = payload.substring(payloadPrefix.length);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null || dateKey(parsed) != raw) return null;
    if (parsed.weekday != DateTime.monday) return null;
    return parsed;
  }

  /// A stable id per week: weeks counted from the Monday 1970-01-05, so the
  /// same Monday always gives the same id and two weeks never share one.
  static int idFor(DateTime weekMonday) {
    final day = DateTime.utc(
      weekMonday.year,
      weekMonday.month,
      weekMonday.day,
    );
    final weeks = day.difference(DateTime.utc(1970, 1, 5)).inDays ~/ 7;
    return idBase + weeks;
  }

  /// The next [weeks] reminder moments after [now], one per calendar week.
  /// A reminder is about the week AFTER the one it fires in, so a Sunday
  /// reminder plans the coming Monday's week. Moments already past are
  /// skipped, so the first week's reminder is dropped once its time has gone.
  ///
  /// Built from calendar fields in [location], so a reminder keeps its
  /// wall-clock time across a daylight-saving change.
  static List<PlanningReminderSlot> times({
    required DateTime now,
    required int weekday,
    required int hour,
    required int minute,
    int weeks = weeksAhead,
    tz.Location? location,
  }) {
    final loc = location ?? tz.local;
    final local = tz.TZDateTime.from(now, loc);
    final mondayOfNow = tz.TZDateTime(
      loc,
      local.year,
      local.month,
      local.day - (local.weekday - DateTime.monday),
    );
    final slots = <PlanningReminderSlot>[];
    for (var week = 0; slots.length < weeks && week < weeks + 2; week++) {
      final fireAt = tz.TZDateTime(
        loc,
        mondayOfNow.year,
        mondayOfNow.month,
        mondayOfNow.day + (weekday - DateTime.monday) + 7 * week,
        hour,
        minute,
      );
      if (!fireAt.isAfter(local)) continue;
      slots.add(
        PlanningReminderSlot(
          fireAt: fireAt,
          plannedWeek: tz.TZDateTime(
            loc,
            mondayOfNow.year,
            mondayOfNow.month,
            mondayOfNow.day + 7 * (week + 1),
          ),
        ),
      );
    }
    return slots;
  }

  /// The weekday and whole hour offered the first time, taken from when the
  /// user planned: the nearest whole hour, held inside waking hours.
  static ({int weekday, int hour}) offeredFor(DateTime planningTime) {
    final rounded = planningTime.minute >= 30
        ? planningTime.hour + 1
        : planningTime.hour;
    return (
      weekday: planningTime.weekday,
      hour: rounded.clamp(earliestOfferedHour, latestOfferedHour),
    );
  }
}
