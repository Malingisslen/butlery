import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// "Ta med nästa vecka" without a household (BUT-2541): saves a week together
/// with the marks on the signed-in person's own recipes that the save changes,
/// so a mark never goes without the week that took its dish.
abstract interface class NextWeekMarkStore {
  /// `WeekPlanStore.saveWithMealBoxTakes`, and in the same batch
  /// `core.nextWeekAt` on each recipe in [marks]: its time, or removed when
  /// null. A recipe that is gone never stops the week: it is then saved
  /// without the marks.
  Future<void> saveWithNextWeekMarks(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
    Map<String, DateTime?> marks,
  );
}
