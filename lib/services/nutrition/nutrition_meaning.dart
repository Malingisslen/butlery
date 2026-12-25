import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';

/// Counts a line the nutrition table does not know as the food the household
/// says it is (BUT-2483, N-60).
abstract final class NutritionMeaning {
  /// Whether an answer could change [line]: no food was found, or only a
  /// nearest relative. A food the household picked for the line stands.
  static bool leavesRoom(NutritionLine line) =>
      line.status != NutritionLineStatus.skipped &&
      !line.chosenByHousehold &&
      (line.food == null || line.relative);

  /// [line], or [entry] read again by [read] as what [meanings] says it is,
  /// under the name the recipe gives it. Its storage key is the answer's, so
  /// a food or an amount the household has given that food counts here too.
  static NutritionLine fill(
    NutritionLine line,
    RecipeIngredient entry,
    Map<String, IngredientData> meanings,
    NutritionLine Function(RecipeIngredient entry) read,
  ) {
    if (meanings.isEmpty || !leavesRoom(line)) return line;
    final name = HouseholdMeaningKey.nameIn(entry.raw);
    final food = meanings[HouseholdMeaningKey.of(entry.raw)]?.swedish;
    if (name == null || food == null) return line;
    final again = read(
      RecipeIngredient(
        amount: entry.amount,
        unit: entry.unit,
        name: food,
        note: entry.note,
        raw: entry.raw.replaceFirst(name, food),
        section: entry.section,
      ),
    );
    return again.food == null && again.status != NutritionLineStatus.skipped
        ? line
        : again.named(line.name);
  }
}
