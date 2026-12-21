import 'package:timezone/timezone.dart' as tz;

/// A dinner on [day] that needs [freezerItem] taken out the evening before.
/// [freezerItem] is the freezer item's name, or null for a frozen meal box,
/// which is thawed whole.
class ThawCandidate {
  const ThawCandidate({
    required this.day,
    required this.dishTitle,
    this.freezerItem,
  });

  final DateTime day;
  final String dishTitle;
  final String? freezerItem;
}

/// One notification: the evening before [dinnerDay] at [ThawReminderSchedule.hour].
class ThawReminderSlot {
  const ThawReminderSlot({
    required this.fireAt,
    required this.dinnerDay,
    required this.dishTitle,
    this.freezerItem,
  });

  final tz.TZDateTime fireAt;
  final DateTime dinnerDay;
  final String dishTitle;
  final String? freezerItem;

  String get payload => ThawReminderSchedule.payloadFor(dinnerDay);
  int get id => ThawReminderSchedule.idFor(dinnerDay);
}

/// When the thaw reminders fire. Pure, so it is testable without the plugin.
abstract final class ThawReminderSchedule {
  static const int hour = 20;

  /// A local notification whose payload starts with this opens the start page.
  static const String payloadPrefix = 'local:thaw:';

  /// Apart from the planning reminders' ids so cancelling one kind never
  /// cancels the other.
  static const int idBase = 7100000;

  static String payloadFor(DateTime dinnerDay) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '$payloadPrefix${dinnerDay.year}-${two(dinnerDay.month)}-${two(dinnerDay.day)}';
  }

  static int idFor(DateTime dinnerDay) {
    final days = DateTime.utc(
      dinnerDay.year,
      dinnerDay.month,
      dinnerDay.day,
    ).difference(DateTime.utc(1970)).inDays;
    return idBase + days;
  }

  /// One slot per dinner day, at 20:00 the evening before, in the phone's
  /// wall-clock time. A moment that has passed is left out, and so is a day
  /// listed twice (the first wins).
  static List<ThawReminderSlot> slots({
    required DateTime now,
    required Iterable<ThawCandidate> candidates,
    tz.Location? location,
  }) {
    final zone = location ?? tz.local;
    final seen = <int>{};
    final slots = <ThawReminderSlot>[];
    for (final c in candidates) {
      final dinner = DateTime(c.day.year, c.day.month, c.day.day);
      if (!seen.add(idFor(dinner))) continue;
      final fireAt = tz.TZDateTime(
        zone,
        dinner.year,
        dinner.month,
        dinner.day - 1,
        hour,
      );
      if (!fireAt.isAfter(tz.TZDateTime.from(now, zone))) continue;
      slots.add(
        ThawReminderSlot(
          fireAt: fireAt,
          dinnerDay: dinner,
          dishTitle: c.dishTitle,
          freezerItem: c.freezerItem,
        ),
      );
    }
    slots.sort((a, b) => a.fireAt.compareTo(b.fireAt));
    return slots;
  }
}
