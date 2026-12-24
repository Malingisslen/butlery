import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/services/notifications/reminder_schedule.dart';

/// Reads the payloads of notifications this device scheduled itself. They are
/// kept apart from `NotificationRoutes`, which is the contract with the
/// server's push types and is tested against `functions/`.
class LocalNotificationPayloadParser {
  const LocalNotificationPayloadParser._();

  /// Every local payload starts with this, so the router can tell it from a
  /// push route before the unknown-route check.
  static const String prefix = 'local:';

  static const String _ownerMark = '|';

  /// [payload] marked with the account it was scheduled for. A reminder can
  /// still be on the phone when someone else has signed in.
  static String forAccount(String payload, String userId) =>
      '$payload$_ownerMark$userId';

  /// Takes the mark off again. [owner] is null for a reminder scheduled by an
  /// app version that did not mark them.
  static ({String payload, String? owner}) splitOwner(String payload) {
    final at = payload.indexOf(_ownerMark);
    if (at < 0) return (payload: payload, owner: null);
    return (
      payload: payload.substring(0, at),
      owner: payload.substring(at + _ownerMark.length),
    );
  }

  static bool isLocal(String? payload) =>
      payload != null && payload.startsWith(prefix);

  /// Where the tap goes, or null when the payload is not one this build
  /// knows (an older or newer app version scheduled it).
  static WeeklyMenuLaunch? parse(String payload) {
    final week = PlanningReminderSchedule.weekFromPayload(payload);
    if (week == null) return null;
    return WeeklyMenuLaunch(weekStart: week, openWishes: true);
  }
}
