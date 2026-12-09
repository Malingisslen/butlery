/// The household week listener as the week menu uses it (BUT-2561 del 2b):
/// open while a week menu is, following the app and the account, and what
/// its trace and analytics event carry.
library;

import 'dart:async';

import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import '../../repositories/fake_week_plan_watcher.dart';

class _FakeTrace extends Fake implements Trace {
  _FakeTrace(this.name);

  final String name;
  final metrics = <String, int>{};
  bool stopped = false;

  @override
  void setMetric(String name, int value) => metrics[name] = value;

  @override
  Future<void> stop() async => stopped = true;
}

void main() {
  late FakeWeekPlanWatcher watcher;
  late StreamController<String?> accounts;
  late List<_FakeTrace> traces;
  late List<(String, Map<String, Object>)> events;
  late String? uid;
  late HouseholdWeekLiveService service;

  setUp(() {
    watcher = FakeWeekPlanWatcher();
    accounts = StreamController<String?>(sync: true);
    traces = [];
    events = [];
    uid = 'user-me';
    service = HouseholdWeekLiveService(
      watcher: watcher,
      currentUserId: () => uid,
      accountChanges: accounts.stream,
      startTrace: (name) async {
        final trace = _FakeTrace(name);
        traces.add(trace);
        return trace;
      },
      logEvent: (name, parameters) => events.add((name, parameters)),
      observeLifecycle: false,
    );
  });

  tearDown(() => accounts.close());

  test('a shown week is watched for the signed-in account only', () async {
    service.show(DateTime(2026, 12, 7));
    uid = null;
    service.show(DateTime(2026, 12, 14));
    await Future<void>.delayed(Duration.zero);
    expect(watcher.calls, ['watch:user-me']);
  });

  test('the listener closes when the last week menu closes', () {
    service
      ..hold()
      ..hold()
      ..release();
    expect(watcher.calls, isEmpty);
    service.release();
    expect(watcher.calls, ['stop']);
  });

  test('the background pauses the listener and coming back resumes it', () {
    for (final state in AppLifecycleState.values) {
      service.didChangeAppLifecycleState(state);
    }
    expect(watcher.calls, ['resume', 'pause', 'pause']);
    expect(
      AppLifecycleState.values.map((s) => s.name),
      ['detached', 'resumed', 'inactive', 'hidden', 'paused'],
      reason: 'the expectation above follows this order',
    );
  });

  test('another account, or none, drops what was kept', () {
    accounts
      ..add('user-me')
      ..add('user-me');
    expect(watcher.calls, isEmpty, reason: 'the first sign-in is no change');
    accounts.add('user-other');
    expect(watcher.calls, ['reset']);
    accounts.add(null);
    expect(watcher.calls, ['reset', 'reset']);
    accounts.add('user-me');
    expect(watcher.calls, ['reset', 'reset']);
  });

  test('a merge is logged with its outcome and nothing else', () {
    service.logMerged(HouseholdMergeOutcome.sameDish);
    expect(events.single.$1, AnalyticsEvents.householdWeekMerged);
    expect(events.single.$2, {'outcome': 'same_dish'});
  });

  test('the first answer\'s wait goes on the first-snapshot trace', () async {
    watcher.firstTimes.add(const Duration(milliseconds: 250));
    await Future<void>.delayed(Duration.zero);
    final trace = traces.single;
    expect(trace.name, 'household_week_first_snapshot');
    expect(trace.metrics, {'wait_ms': 250});
    expect(trace.stopped, isTrue);
  });

  test('a merge runs inside its trace, stopped when the merge fails', () async {
    expect(await service.traceMerge(() async => 7), 7);
    await expectLater(
      service.traceMerge<int>(() async => throw StateError('x')),
      throwsStateError,
    );
    expect(traces.map((t) => t.name), [
      'household_week_merge',
      'household_week_merge',
    ]);
    expect(traces.every((t) => t.stopped), isTrue);
  });

  test('disposing stops watching and stops following the account', () async {
    await service.dispose();
    expect(watcher.calls, ['stop']);
    expect(accounts.hasListener, isFalse);
  });
}
