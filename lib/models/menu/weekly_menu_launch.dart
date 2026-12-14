/// What opens the week menu from outside the menu tab: a week to show, and
/// whether the wishes sheet comes up on it.
class WeeklyMenuLaunch {
  const WeeklyMenuLaunch({required this.weekStart, this.openWishes = false});

  /// A day in the week to show; the menu reads the week that contains it.
  final DateTime weekStart;

  final bool openWishes;
}
