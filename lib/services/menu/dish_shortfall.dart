import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';

/// Why a meal has few dishes to offer: how many recipes each demand kept out,
/// a recipe counted once, at the first demand that refuses it. Pure.
class DishShortfall {
  const DishShortfall({
    this.unsafe = 0,
    this.offWish = 0,
    this.inWeek = 0,
  });

  /// Not known to fit the tracked allergens and diets.
  final int unsafe;

  /// Not what the week was wished to be.
  final int offWish;

  /// Already in the week.
  final int inWeek;

  /// The recipes for [meal] (a menu key, matched as the generator matches it)
  /// among [hidden] (what the allergen and diet filter
  /// took) and [pool] (what it left).
  ///
  /// Null when a recipe outside [offered] still passes every demand: the
  /// shortage then has a cause this cannot name. Null too when no recipe at
  /// all was handed in: a failed load looks the same as an empty library.
  static DishShortfall? count({
    required Iterable<Recipe> hidden,
    required Iterable<Recipe> pool,
    required String meal,
    required bool Function(Recipe recipe) fitsWish,
    required Set<String> inWeekIds,
    required Set<String> offered,
  }) {
    if (hidden.isEmpty && pool.isEmpty) return null;
    bool forMeal(Recipe r) =>
        !offered.contains(r.id) && fitsMealSlot(r.mealType, meal);
    var offWish = 0;
    var inWeek = 0;
    for (final r in pool.where(forMeal)) {
      if (!fitsWish(r)) {
        offWish++;
      } else if (inWeekIds.contains(r.id)) {
        inWeek++;
      } else {
        return null;
      }
    }
    return DishShortfall(
      unsafe: hidden.where(forMeal).length,
      offWish: offWish,
      inWeek: inWeek,
    );
  }
}
