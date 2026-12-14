/// The household week store as the app builds it after BUT-2561 del 2b: a
/// read of the watched week is answered by the one listener, and only a read
/// it cannot answer goes to the server. Counts what Firestore would bill.
library;

import 'dart:async';

import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_base_copies.dart';
import 'package:butlery/repositories/household_week_live.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';

import 'veckomeny_flow_harness.dart';

class _NoTrace extends Fake implements Trace {
  @override
  Future<void> stop() async {}
}

/// The week menu's listener service over [watcher], sending no trace or
/// analytics event.
HouseholdWeekLiveService flowLiveService(WeekPlanWatcher watcher) =>
    HouseholdWeekLiveService(
      watcher: watcher,
      currentUserId: () => flowUserId,
      startTrace: (_) async => _NoTrace(),
      logEvent: (_, _) {},
      observeLifecycle: false,
    );

class LiveHouseholdStore implements WeekPlanStore {
  LiveHouseholdStore({required String? Function() currentUserId}) {
    live = HouseholdWeekLive(
      listen: _listen,
      mayListen: (_) async => true,
      baseCopies: HouseholdWeekBaseCopies(),
      currentUserId: currentUserId,
    );
  }

  final MemoryPlanRepository stored = MemoryPlanRepository();
  late final HouseholdWeekLive live;
  final _open = <String, StreamController<HouseholdWeekSnapshot>>{};

  /// Listeners opened.
  int listens = 0;

  /// Documents the listeners were sent: one billed read each.
  int listenerReads = 0;

  /// Reads of the week the listener did not answer: one `get` each.
  int gets = 0;

  Stream<HouseholdWeekSnapshot> _listen(String hid, String weekKey) {
    listens++;
    final id = '${hid}_$weekKey';
    late final StreamController<HouseholdWeekSnapshot> c;
    c = StreamController<HouseholdWeekSnapshot>(
      onListen: () => scheduleMicrotask(() {
        listenerReads++;
        c.add((week: stored.plans[id], fromCache: false, pendingWrites: false));
      }),
      onCancel: () => _open.remove(id),
    );
    _open[id] = c;
    return c.stream;
  }

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final watched = await live.read(
      userId,
      HouseholdWeekLive.weekKeyOf(weekStart),
    );
    if (watched.answered) return watched.week;
    gets++;
    return stored.fetchForWeek(userId: userId, weekStart: weekStart);
  }

  /// The listener sees this device's save at once, with its write pending;
  /// the server's copy of it is billed when it reaches the listener.
  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    final listener = _open[plan.id];
    listener?.add((week: plan, fromCache: false, pendingWrites: true));
    await stored.save(plan);
    if (listener != null) listenerReads++;
  }

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => save(plan);

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) => stored.removeRecipeFromAllPlans(userId: userId, recipeId: recipeId);
}
