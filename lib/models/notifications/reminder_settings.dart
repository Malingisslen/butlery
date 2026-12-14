import 'package:butlery/services/notifications/reminder_schedule.dart';

/// One account's local reminder choices on this device.
class ReminderSettings {
  const ReminderSettings({
    this.planningEnabled = false,
    this.weekday = DateTime.sunday,
    this.hour = 18,
    this.minute = 0,
    this.offerShown = false,
  });

  final bool planningEnabled;

  /// [DateTime.monday] to [DateTime.sunday].
  final int weekday;
  final int hour;
  final int minute;

  /// The one-time offer after the first menu has been answered, either way.
  final bool offerShown;

  ReminderSettings copyWith({
    bool? planningEnabled,
    int? weekday,
    int? hour,
    int? minute,
    bool? offerShown,
  }) => ReminderSettings(
    planningEnabled: planningEnabled ?? this.planningEnabled,
    weekday: weekday ?? this.weekday,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    offerShown: offerShown ?? this.offerShown,
  );

  Map<String, Object> toJson() => {
    'planningEnabled': planningEnabled,
    'weekday': weekday,
    'hour': hour,
    'minute': minute,
    'offerShown': offerShown,
  };

  /// A value that is missing or out of range falls back to its default, so a
  /// damaged record never schedules a reminder at an impossible time.
  factory ReminderSettings.fromJson(Map<String, dynamic> json) {
    const defaults = ReminderSettings();
    int ranged(Object? v, int min, int max, int fallback) =>
        v is int && v >= min && v <= max ? v : fallback;
    return ReminderSettings(
      planningEnabled: json['planningEnabled'] == true,
      weekday: ranged(
        json['weekday'],
        DateTime.monday,
        DateTime.sunday,
        defaults.weekday,
      ),
      hour: ranged(json['hour'], 0, 23, defaults.hour),
      minute: ranged(json['minute'], 0, 59, defaults.minute),
      offerShown: json['offerShown'] == true,
    );
  }

  /// The settings the one-time offer shows, from when the user planned.
  factory ReminderSettings.offeredAt(DateTime planningTime) {
    final offered = PlanningReminderSchedule.offeredFor(planningTime);
    return ReminderSettings(weekday: offered.weekday, hour: offered.hour);
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderSettings &&
      other.planningEnabled == planningEnabled &&
      other.weekday == weekday &&
      other.hour == hour &&
      other.minute == minute &&
      other.offerShown == offerShown;

  @override
  int get hashCode =>
      Object.hash(planningEnabled, weekday, hour, minute, offerShown);
}
