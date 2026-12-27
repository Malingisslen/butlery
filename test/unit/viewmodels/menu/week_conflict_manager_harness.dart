/// A week menu screen and a server for [WeekConflictManager]'s tests
/// (BUT-2561 del 2b). The server refuses a save that does not name the week
/// it holds as its base, as `weekSaveBuiltOnStored` does.
library;

import 'dart:async';

import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';
import 'package:butlery/viewmodels/menu/week_conflict_manager.dart';

import '../../repositories/fake_week_plan_watcher.dart';
import '../../services/menu/household_week_merge_fixtures.dart';

class _MockUserService extends Mock implements UserService {}

class _NoTrace extends Fake implements Trace {
  @override
  Future<void> stop() async {}
}

class ConflictServer implements WeeklyMenuPlanRepository {
  ConflictServer(this._copies);

  /// Where a save is kept while it is sent, and dropped from when refused,
  /// as the household week repository does with its base copies.
  final FakeWeekPlanWatcher _copies;

  WeeklyMenuPlan? stored;
  final saves = <WeeklyMenuPlan>[];

  /// Runs as a save arrives, before it is judged: another writer's save
  /// landing first.
  void Function(WeeklyMenuPlan plan)? beforeSave;

  /// While set, a save waits for it before it is judged.
  Completer<void>? gate;

  Object? failure;

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    saves.add(plan);
    _copies.keep(plan);
    beforeSave?.call(plan);
    final waitFor = gate;
    if (waitFor != null) await waitFor.future;
    final refusal = failure;
    final held = stored;
    if (refusal == null &&
        (held == null || held.id != plan.id || plan.baseRevId == held.revId)) {
      stored = plan;
      return;
    }
    _copies.kept.remove('${plan.id}/${plan.revId}');
    throw refusal ?? WeekPlanConflictException(held!);
  }

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => save(plan);

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async => stored;

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async => 0;

  @override
  Future<int> deleteAllByUser(String userId) async => 0;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async => const [];
}

/// The week menu as the manager sees it, with the view model's
/// publish-then-save.
class ConflictScreen {
  ConflictScreen({this.maxAttempts = 3}) {
    service = WeeklyMenuPlanService(
      repository: server,
      userService: _MockUserService(),
    );
    live = HouseholdWeekLiveService(
      watcher: watcher,
      currentUserId: () => mergeMe,
      startTrace: (name) async {
        traces.add(name);
        return _NoTrace();
      },
      logEvent: (name, parameters) => events.add(parameters['outcome']!),
      observeLifecycle: false,
    );
    manager = WeekConflictManager(
      service: service,
      live: live,
      maxAttempts: maxAttempts,
      host: WeekConflictHost(
        shown: () => plan,
        show: (p) => plan = p,
        isDisposed: () => disposed,
        publishThenSave: publishThenSave,
        clearError: () {},
        setError: errors.add,
        refresh: refreshed.add,
        suitsLunchbox: (_) => true,
        recipeFor: (id) => recipes[id],
        readRosterIds: () {
          rosterReads++;
          return readRoster();
        },
      ),
    );
    manager.weekConflicts.listen(conflicts.add);
    manager.householdMerges.listen(merges.add);
    manager.householdChanges.listen(changes.add);
  }

  final int maxAttempts;
  final watcher = FakeWeekPlanWatcher();
  late final server = ConflictServer(watcher);
  late final WeeklyMenuPlanService service;
  late final HouseholdWeekLiveService live;
  late final WeekConflictManager manager;

  WeeklyMenuPlan? plan;
  bool disposed = false;

  /// The recipes read on this phone.
  Map<String, Recipe> recipes = const {};

  /// Who lives in the household when a merge asks.
  Future<List<String>?> Function() readRoster = () async => null;
  int rosterReads = 0;
  final errors = <String>[];
  final refreshed = <String?>[];
  final traces = <String>[];
  final events = <Object>[];
  final conflicts = <WeekConflict>[];
  final merges = <HouseholdMerge>[];
  final changes = <HouseholdWeekChange>[];

  /// [week] is stored, on screen, and kept as a revision a merge can use.
  void start(WeeklyMenuPlan week) {
    server.stored = week;
    watcher.keep(week);
    plan = week;
  }

  Future<void> publishThenSave(
    WeeklyMenuPlan updated,
    WeeklyMenuPlan previous,
  ) async {
    final next = updated.nextRevision();
    plan = next;
    try {
      await manager.save(next, previous: previous);
    } on WeekPlanConflictException catch (e) {
      if (await manager.onConflict(next, e)) return;
      rethrow;
    }
  }

  /// An edit made on the week on screen.
  Future<void> edit(List<WeeklyMenuPlanEntry> entries) {
    final current = plan!;
    return publishThenSave(current.copyWith(entries: entries), current);
  }

  /// Ångra after "Rensa veckan" as the week menu makes it: [cleared] laid
  /// back on the week shown. False when it does not stand.
  Future<bool> undo(List<WeeklyMenuPlanEntry> cleared) async {
    final back = HouseholdPutBack.restoreOnTop(plan!, cleared);
    if (back == null) return false;
    final next = back.nextRevision();
    plan = next;
    try {
      await manager.save(next, undoing: cleared);
      return true;
    } on WeekPlanConflictException catch (e) {
      return manager.onConflict(next, e);
    }
  }

  /// Someone else's save of [entries] on the stored week.
  WeeklyMenuPlan theyStore(List<WeeklyMenuPlanEntry> entries) {
    final theirs = server.stored!.copyWith(entries: entries).nextRevision();
    server.stored = theirs;
    return theirs;
  }
}

WeeklyMenuPlan ownWeek(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan(
  id: 'user-me_2026-W50',
  userId: mergeMe,
  weekStartDate: DateTime(2026, 12, 7),
  entries: entries,
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
  revId: 'own-1',
);

List<String> dishesOf(WeeklyMenuPlan? week) =>
    (week?.entries ?? const <WeeklyMenuPlanEntry>[]).map(showDish).toList()
      ..sort();
