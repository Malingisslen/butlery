import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/next_week_mark_store.dart';
import 'package:butlery/repositories/interfaces/own_week_reader.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/household_week_scope.dart';

/// The week repository the app uses: a person's own weeks, or their
/// household's when [HouseholdWeekScope] names one (BUT-2561).
///
/// A read follows the scope, so a household member opens the household's
/// week; an empty one comes back already stamped with the household, so the
/// first save lands there. A save follows the week it is given
/// (`householdId`), never the scope at the time of saving, so a week read
/// before a change of scope is saved where it came from. A scope that cannot
/// be established fails the read, which the week menu shows as a failed read
/// rather than quietly showing the person's own week.
///
/// GDPR export and deletion are the person's own weeks only; the household's
/// weeks have their own export section and are deleted by the server.
///
/// As a [WeekPlanWatcher] it watches the household's week through
/// [householdWatcher] and never a person's own. When the scope names another
/// household, or none, what was kept for the old one is dropped.
///
/// As an [OwnWeekReader] it reads the person's own week whatever the scope
/// names, for "Min resa" (hushållet del 5b, Vägval B).
class WeekPlanRouter
    implements
        WeeklyMenuPlanRepository,
        WeekPlanWatcher,
        OwnWeekReader,
        FreshWeekReader,
        NextWeekMarkStore {
  WeekPlanRouter({
    required WeeklyMenuPlanRepository personal,
    required WeekPlanStore household,
    required HouseholdWeekScope scope,
    WeekPlanWatcher? householdWatcher,
  }) : _personal = personal,
       _household = household,
       _scope = scope,
       _watcher = householdWatcher;

  final WeeklyMenuPlanRepository _personal;
  final WeekPlanStore _household;
  final HouseholdWeekScope _scope;
  final WeekPlanWatcher? _watcher;

  /// The household the listener and the kept copies belong to.
  String? _scopedHousehold;

  void _noteScope(String? householdId) {
    if (householdId == _scopedHousehold) return;
    final hadOne = _scopedHousehold != null;
    _scopedHousehold = householdId;
    if (hadOne) _watcher?.resetWatching();
  }

  @override
  Future<void> watchWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final watcher = _watcher;
    if (watcher == null) return;
    final String? householdId;
    try {
      householdId = await _scope.householdIdFor(userId);
    } catch (e) {
      // The read of the week reports an unknown scope; nothing to watch.
      watcher.stopWatching();
      return;
    }
    _noteScope(householdId);
    if (householdId == null) {
      watcher.stopWatching();
      return;
    }
    await watcher.watchWeek(userId: householdId, weekStart: weekStart);
  }

  @override
  void pauseWatching() => _watcher?.pauseWatching();

  @override
  void resumeWatching() => _watcher?.resumeWatching();

  @override
  void stopWatching() => _watcher?.stopWatching();

  @override
  void resetWatching() {
    _scopedHousehold = null;
    _watcher?.resetWatching();
  }

  /// A refused listener may mean the membership is gone, so the next read
  /// asks for the scope again.
  @override
  Stream<WeeklyMenuPlan> get watchedWeeks =>
      _watcher?.watchedWeeks.handleError((Object e) {
        if (e is PermissionDeniedException) _scope.invalidate();
        throw e;
      }) ??
      const Stream.empty();

  @override
  Stream<Duration> get firstAnswerTimes =>
      _watcher?.firstAnswerTimes ?? const Stream.empty();

  @override
  WeeklyMenuPlan? knownRevision(String weekId, String revId) =>
      _watcher?.knownRevision(weekId, revId);

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final householdId = await _scope.householdIdFor(userId);
    _noteScope(householdId);
    if (householdId == null) {
      return _personal.fetchForWeek(userId: userId, weekStart: weekStart);
    }
    final stored = await _refusalDropsScope(
      () => _household.fetchForWeek(userId: householdId, weekStart: weekStart),
    );
    return stored ??
        WeeklyMenuPlan.emptyHousehold(
          householdId: householdId,
          date: weekStart,
        );
  }

  /// A store that cannot say where its answer came from is taken for a copy.
  /// A household week nobody has planned comes back empty and stamped, as from
  /// [fetchForWeek]: a null would be taken for the person's own empty week.
  @override
  Future<FreshWeek> fetchFreshWeek({
    required String userId,
    required DateTime weekStart,
    bool copyOnly = false,
  }) async {
    final householdId = await _scope.householdIdFor(userId);
    _noteScope(householdId);
    if (householdId == null) {
      return switch (_personal) {
        final FreshWeekReader own => own.fetchFreshWeek(
          userId: userId,
          weekStart: weekStart,
          copyOnly: copyOnly,
        ),
        final own => (
          week: await own.fetchForWeek(userId: userId, weekStart: weekStart),
          fromServer: false,
        ),
      };
    }
    final (:week, :fromServer) = await _refusalDropsScope(
      () async => switch (_household) {
        final FreshWeekReader shared => await shared.fetchFreshWeek(
          userId: householdId,
          weekStart: weekStart,
          copyOnly: copyOnly,
        ),
        final shared => (
          week: await shared.fetchForWeek(
            userId: householdId,
            weekStart: weekStart,
          ),
          fromServer: false,
        ),
      },
    );
    return (
      week:
          week ??
          WeeklyMenuPlan.emptyHousehold(
            householdId: householdId,
            date: weekStart,
          ),
      fromServer: fromServer,
    );
  }

  /// Asks nothing of the scope and leaves the household's listener and kept
  /// copies alone: the household week stays what the scope names.
  @override
  Future<WeeklyMenuPlan?> fetchOwnWeek({
    required String userId,
    required DateTime weekStart,
  }) => _personal.fetchForWeek(userId: userId, weekStart: weekStart);

  @override
  Future<void> save(WeeklyMenuPlan plan) => plan.householdId == null
      ? _personal.save(plan)
      : _refusalDropsScope(() => _household.save(plan));

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => plan.householdId == null
      ? _personal.saveWithMealBoxTakes(plan, takes)
      : _refusalDropsScope(() => _household.saveWithMealBoxTakes(plan, takes));

  /// A store that keeps no marks saves the week without them.
  @override
  Future<void> saveWithNextWeekMarks(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
    Map<String, DateTime?> marks,
  ) {
    final own = plan.householdId == null;
    return switch (own ? _personal : _household) {
      final NextWeekMarkStore store when own => store.saveWithNextWeekMarks(
        plan,
        takes,
        marks,
      ),
      final NextWeekMarkStore store => _refusalDropsScope(
        () => store.saveWithNextWeekMarks(plan, takes, marks),
      ),
      _ => saveWithMealBoxTakes(plan, takes),
    };
  }

  /// The person's own weeks, then the household's from this week on. A failed
  /// household scrub is logged and leaves those weeks as they are; the recipe
  /// is already deleted by then (BUT-893).
  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async {
    final own = await _personal.removeRecipeFromAllPlans(
      userId: userId,
      recipeId: recipeId,
    );
    try {
      final householdId = await _scope.householdIdFor(userId);
      if (householdId == null) return own;
      return own +
          await _household.removeRecipeFromAllPlans(
            userId: householdId,
            recipeId: recipeId,
          );
    } catch (e) {
      AppLogger.warning('Household weeks kept recipe $recipeId: $e');
      return own;
    }
  }

  @override
  Future<int> deleteAllByUser(String userId) =>
      _personal.deleteAllByUser(userId);

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) => _personal.exportAllByUser(userId, maxDocuments: maxDocuments);

  /// A refusal that is not a conflict means the membership the scope was
  /// built on may be gone, so the next read asks again.
  Future<T> _refusalDropsScope<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PermissionDeniedException {
      _scope.invalidate();
      rethrow;
    }
  }
}
