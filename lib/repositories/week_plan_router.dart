import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/week_plan_store.dart';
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
class WeekPlanRouter implements WeeklyMenuPlanRepository {
  WeekPlanRouter({
    required WeeklyMenuPlanRepository personal,
    required WeekPlanStore household,
    required HouseholdWeekScope scope,
  }) : _personal = personal,
       _household = household,
       _scope = scope;

  final WeeklyMenuPlanRepository _personal;
  final WeekPlanStore _household;
  final HouseholdWeekScope _scope;

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    final householdId = await _scope.householdIdFor(userId);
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
