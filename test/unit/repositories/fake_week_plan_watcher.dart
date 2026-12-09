/// A [WeekPlanWatcher] that records what it was asked and lets a test send
/// server copies, first-answer times and kept revisions (BUT-2561 del 2b).
library;

import 'dart:async';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';

class FakeWeekPlanWatcher implements WeekPlanWatcher {
  final calls = <String>[];
  final weeks = StreamController<WeeklyMenuPlan>.broadcast(sync: true);
  final firstTimes = StreamController<Duration>.broadcast(sync: true);
  final kept = <String, WeeklyMenuPlan>{};

  /// Keeps [plan] as a revision [knownRevision] can return.
  void keep(WeeklyMenuPlan plan) => kept['${plan.id}/${plan.revId}'] = plan;

  @override
  Future<void> watchWeek({
    required String userId,
    required DateTime weekStart,
  }) async => calls.add('watch:$userId');

  @override
  void pauseWatching() => calls.add('pause');

  @override
  void resumeWatching() => calls.add('resume');

  @override
  void stopWatching() => calls.add('stop');

  @override
  void resetWatching() => calls.add('reset');

  @override
  Stream<WeeklyMenuPlan> get watchedWeeks => weeks.stream;

  @override
  Stream<Duration> get firstAnswerTimes => firstTimes.stream;

  @override
  WeeklyMenuPlan? knownRevision(String weekId, String revId) =>
      kept['$weekId/$revId'];
}
