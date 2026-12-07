import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The calls a week view needs from wherever a week is stored: a person's
/// own weeks or a household's (BUT-2561). GDPR export and
/// deletion are not here: they belong to the person's own repository only.
abstract class WeekPlanStore {
  /// The week containing [weekStart], or null when none is saved.
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  });

  /// Upsert [plan] as the revision it carries (`revId` minted by the caller).
  Future<void> save(WeeklyMenuPlan plan);

  /// [save] plus the fridge and freezer box takes, in one batch.
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  );

  /// Removes [recipeId] from the weeks of [userId]; returns how many changed.
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  });
}
