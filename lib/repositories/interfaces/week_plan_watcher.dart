import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// One listener on the week a screen shows (BUT-2561): a household's week,
/// which several people change while it is open. A person's own week is not
/// watched.
abstract interface class WeekPlanWatcher {
  /// Watches the week of [weekStart] that [userId] plans in, closing the
  /// listener on any other week.
  Future<void> watchWeek({required String userId, required DateTime weekStart});

  /// The app went to the background: the listener closes after a while.
  void pauseWatching();

  /// The app is back: a listener closed meanwhile starts again.
  void resumeWatching();

  /// No screen shows a week any more.
  void stopWatching();

  /// The account or the household changed: closes the listener and drops
  /// every copy kept for the one before.
  void resetWatching();

  /// Each copy of the watched week the server sends. A listener the server
  /// refuses ends with a `PermissionDeniedException` here and is not started
  /// again on its own.
  Stream<WeeklyMenuPlan> get watchedWeeks;

  /// How long each listener waited for its first answer from the server.
  Stream<Duration> get firstAnswerTimes;

  /// Revision [revId] of week [weekId] as the server held it or this device
  /// sent it, or null when it is not kept here.
  WeeklyMenuPlan? knownRevision(String weekId, String revId);
}
