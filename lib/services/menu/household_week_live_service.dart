import 'dart:async';

import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/widgets.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/performance/firebase_performance_service.dart';

/// What the week menu needs from the household week's listener (BUT-2561):
/// which week it shows, the copies the server sends, the revisions kept for
/// a merge, and the merge's trace and analytics event. The listener follows
/// the app into the background and back, and everything kept for an account
/// goes when another account signs in or nobody is signed in.
class HouseholdWeekLiveService extends BaseService with WidgetsBindingObserver {
  HouseholdWeekLiveService({
    required WeekPlanWatcher watcher,
    required String? Function() currentUserId,
    Stream<String?>? accountChanges,
    Future<Trace> Function(String name)? startTrace,
    void Function(String name, Map<String, Object> parameters)? logEvent,
    bool observeLifecycle = true,
  }) : _watcher = watcher,
       _currentUserId = currentUserId,
       _startTrace = startTrace ?? FirebasePerformanceService.startTrace,
       _logEvent = logEvent ?? _tryLog,
       _observesLifecycle = observeLifecycle {
    _accountSub = accountChanges?.listen(_onAccount);
    _firstAnswerSub = watcher.firstAnswerTimes.listen(_recordFirstAnswer);
    if (observeLifecycle) WidgetsBinding.instance.addObserver(this);
  }

  static const firstSnapshotTrace = 'household_week_first_snapshot';
  static const mergeTrace = 'household_week_merge';

  final WeekPlanWatcher _watcher;
  final String? Function() _currentUserId;
  final Future<Trace> Function(String name) _startTrace;
  final void Function(String name, Map<String, Object> parameters) _logEvent;
  final bool _observesLifecycle;
  StreamSubscription<String?>? _accountSub;
  StreamSubscription<Duration>? _firstAnswerSub;
  String? _account;

  @override
  String get serviceName => 'HouseholdWeekLiveService';

  static void _tryLog(String name, Map<String, Object> parameters) =>
      AnalyticsService.tryLog(name, parameters: parameters);

  /// Each copy of the shown household week the server sends.
  Stream<WeeklyMenuPlan> get serverWeeks => _watcher.watchedWeeks;

  /// The week menu shows the week of [weekStart]; a household week gets the
  /// listener.
  void show(DateTime weekStart) {
    final userId = _currentUserId();
    if (userId == null) return;
    unawaited(
      _watcher
          .watchWeek(userId: userId, weekStart: weekStart)
          .catchError(
            (Object e) => AppLogger.warning(
              'Household week not watched: ${e.runtimeType}',
            ),
          ),
    );
  }

  /// A week menu opened.
  void hold() => _holders++;

  /// A week menu closed; with none left open the listener closes.
  void release() {
    if (_holders > 0) _holders--;
    if (_holders == 0) _watcher.stopWatching();
  }

  int _holders = 0;

  /// Min resa (hushållet del 5b): the week menu shows the person's own week,
  /// so the household week's listener closes after its grace and the app
  /// coming back does not open it again until [wake].
  void rest() {
    _resting = true;
    _watcher.pauseWatching();
  }

  /// The household week is on screen again after [rest].
  void wake() {
    if (!_resting) return;
    _resting = false;
    _watcher.resumeWatching();
  }

  bool _resting = false;

  /// Revision [revId] of week [weekId] as the server held it or this device
  /// sent it, or null.
  WeeklyMenuPlan? knownRevision(String weekId, String revId) =>
      _watcher.knownRevision(weekId, revId);

  /// [run] inside the `household_week_merge` trace.
  Future<T> traceMerge<T>(Future<T> Function() run) async {
    final trace = await _startTrace(mergeTrace);
    try {
      return await run();
    } finally {
      await trace.stop();
    }
  }

  /// `household_week_merged`, carrying the outcome only.
  void logMerged(HouseholdMergeOutcome outcome) => _logEvent(
    AnalyticsEvents.householdWeekMerged,
    {'outcome': outcome.analyticsName},
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_resting) _watcher.resumeWatching();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _watcher.pauseWatching();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _onAccount(String? uid) {
    if (uid == _account) return;
    final previous = _account;
    _account = uid;
    if (previous != null) _watcher.resetWatching();
  }

  /// The wait is measured where the listener lives, so the trace carries it
  /// as a metric rather than as its own span.
  Future<void> _recordFirstAnswer(Duration waited) async {
    try {
      final trace = await _startTrace(firstSnapshotTrace);
      trace.setMetric('wait_ms', waited.inMilliseconds);
      await trace.stop();
    } catch (e) {
      AppLogger.warning('First-snapshot trace not recorded: ${e.runtimeType}');
    }
  }

  @override
  Future<void> onDispose() async {
    if (_observesLifecycle) WidgetsBinding.instance.removeObserver(this);
    await _accountSub?.cancel();
    await _firstAnswerSub?.cancel();
    _watcher.stopWatching();
  }
}
