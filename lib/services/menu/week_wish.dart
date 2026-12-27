import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/ingredient_exclusion.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu_service.dart';

/// What the week was asked to be, for the dishes offered after it was made: a
/// swap or an empty place must not bring back what the wish kept out. Pure.
///
/// Stricter than generation on one point: "utan nötter" lets an untagged
/// recipe into a generated week (Malin 2026-12-04), but a suggestion here
/// needs a trusted FREE.
class WeekWish {
  const WeekWish(this.requests, {this.foods = const {}});

  static const none = WeekWish([]);

  /// One per wish the week was built from; a dish offered follows them all.
  final List<ParsedMenuRequest> requests;

  /// Foods taken away from the week in "Vad vill du ändra?" ("laxen"), found
  /// as the list of dishes there finds them, the title included.
  final Set<String> foods;

  /// What the wishes together say about cheap dishes.
  ThriftWish get thrift => ThriftWish(
    wholeWeek: requests.any((r) => r.cheapWeek),
    dishes: requests.fold(0, (n, r) => n + r.thrift.dishes),
  );

  bool _holdsATakenFood(Recipe recipe) =>
      foods.any((food) => IngredientExclusion.holds(recipe, food));

  /// Whether [recipe] is free of all a wish said "utan" about: allergens and
  /// single ingredients ("utan cashewnötter" is no allergen to the parser),
  /// and of [foods].
  bool keepsOut(Recipe recipe) {
    if (_holdsATakenFood(recipe)) return false;
    final avoid = {
      for (final r in requests) ...r.globalAllergenAvoid,
      ..._perDishAllergens,
    };
    if (avoid.isNotEmpty &&
        !MenuService.matchesConstraint(
          recipe,
          RecipeConstraint(count: 1, allergenFree: avoid),
        )) {
      return false;
    }
    return !requests.any(
      (r) => r.globalExcludedTags.any(
        (word) =>
            (recipe.tagResult?.tags.contains(word) ?? false) ||
            IngredientExclusion.recipeContainsWord(recipe, word),
      ),
    );
  }

  /// Whether [recipe] at [meal] follows the wish: its allergens, diets, left
  /// out ingredients and time limit. What only some of the meal's dishes were
  /// asked to be ("varav 2 vegetariska") does not bind.
  bool fits(Recipe recipe, MealSlot meal) =>
      keepsOut(recipe) &&
      requests.every(
        (r) =>
            MenuService.passesWeekWide(recipe, r) &&
            MenuService.matchesConstraint(recipe, _sharedAt(r, meal)),
      );

  /// The diets [fits] asks of a dish at [meal].
  Set<String> dietsAt(MealSlot meal) => {
    for (final r in requests) ..._sharedAt(r, meal).dietaryFree,
  };

  /// Whether a [recipe] already at [meal] may stay: it passes the week-wide
  /// wish as generation reads it, and the allergens every dish of the meal was
  /// to be free of.
  bool mayStay(Recipe recipe, MealSlot meal) => requests.every((r) {
    final perDish = [
      for (final slot in r.slotRequests)
        if (mapMealTypeToSlot(slot.mealType) == meal)
          for (final sub in slot.subRequests) sub.allergenFree,
    ];
    return MenuService.passesWeekWide(recipe, r) &&
        MenuService.matchesConstraint(
          recipe,
          RecipeConstraint(
            count: 1,
            allergenFree: perDish.isEmpty
                ? const {}
                : perDish.reduce((a, b) => a.intersection(b)),
          ),
        );
  });

  Set<String> get _perDishAllergens => {
    for (final r in requests) ...[
      for (final slot in r.slotRequests)
        for (final sub in slot.subRequests) ...sub.allergenFree,
      for (final pin in r.dayPins) ...pin.constraint.allergenFree,
    ],
  };

  /// Whether [recipe] may join the week when its open places are filled: as
  /// [fits], or [keepsOut] when the person [asked] for something new, but an
  /// unlabelled recipe passes "utan nötter" as it did when the week was made.
  bool joins(Recipe recipe, MealSlot meal, {required bool asked}) {
    if (_holdsATakenFood(recipe)) return false;
    if (recipe.tagResult == null && _perDishAllergens.isEmpty) {
      return requests.every(
        (r) =>
            MenuService.passesWeekWide(recipe, r) &&
            (asked ||
                MenuService.matchesConstraint(recipe, _sharedAt(r, meal))),
      );
    }
    return asked ? keepsOut(recipe) : fits(recipe, meal);
  }

  RecipeConstraint _sharedAt(ParsedMenuRequest r, MealSlot meal) {
    final subs = [
      for (final slot in r.slotRequests)
        if (mapMealTypeToSlot(slot.mealType) == meal)
          for (final sub in slot.subRequests) sub.demanded,
    ];
    // "En vegetarisk middag" added to a week of other dishes is about that
    // one; "2 middagar" added to five vegetarian ones frees none of them.
    final oneAddedDish =
        requests.length > 1 && subs.fold(0, (n, s) => n + s.count) == 1;
    var diets = <String>{};
    int? minutes;
    if (subs.isNotEmpty && !oneAddedDish) {
      diets = subs
          .map((s) => s.dietaryFree)
          .reduce((a, b) => a.intersection(b));
      final limits = subs.map((s) => s.maxTimeMinutes).toList();
      if (!limits.contains(null)) {
        minutes = limits.cast<int>().reduce((a, b) => a > b ? a : b);
      }
    }
    return RecipeConstraint(
      count: 1,
      dietaryFree: diets,
      maxTimeMinutes: minutes,
    ).withWeek(r.globalDietaryRequire, r.weekMaxTimeMinutes);
  }
}
