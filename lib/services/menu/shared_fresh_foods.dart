import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/services/pantry/food_keeping_words.dart';

/// The fresh foods of a dish that come in a bigger pack than one dish takes
/// (BUT-2495): a second dish with the same food uses the rest of the spinach.
/// Pure: the rows are matched against the registry by the caller.
///
/// Meat and fish are left out, since there the week is to vary, and so is
/// what every home has or what keeps for weeks.
abstract final class SharedFreshFoods {
  /// The nudge for a dish that uses the rest of a pack, in any week and when
  /// the week is to be cheap.
  static const double nudge = 1.3;
  static const double strongNudge = 9;

  static const _groups = [
    'vegetable/cruciferous',
    'vegetable/fruit-veg',
    'vegetable/leaf',
    'vegetable/legume',
    'vegetable/mushroom',
    'vegetable/onion-family',
    'vegetable/sprout',
    'vegetable/stem',
  ];
  static const _herbs = 'spice/herb-fresh';

  // Dairy is named one by one: most of the group is milk, butter and cheese
  // that keeps.
  static const _dairy = {
    'cream',
    'cream-heavy',
    'cream-light',
    'cream-double',
    'cream-lactose-free', //
    'cream-half-and-half',
    'cream-sour',
    'cream-sour-light',
    'cream-fraiche-full',
    'crème-fraiche',
    'cream-cheese',
    'cream-cheese-light',
    'smetana',
    'oat-cream',
    'soy-cream', 'buttermilk', 'filmjolk', 'kefir', 'cottage-cheese', 'quark',
    'mascarpone', 'ricotta', 'ricottaost', 'mozzarella', 'mozzarella-buffalo',
    'burrata',
    'yoghurt',
    'rysk-yoghurt',
    'yogurt-greek',
    'yogurt-greek-fat-free',
    'yogurt-lactose-free', 'yogurt-natural', 'yogurt-skyr', 'yogurt-goat',
    'yogurt-sheep',
  };

  // Bought one at a time, so nothing is left over.
  static const _single = {
    'avocado', 'chili-green', 'chili-red', 'chili-habanero', 'jalapeno', //
    'salad-generic', 'mixed-salad', 'gronsaksblandning', 'citrusskål',
  };

  static final _choice = RegExp(
    r'\beller\b|[a-zåäö]\s*/\s*[a-zåäö]|\balt\b|\bvalfri',
  );
  // "Crème fraiche paprika & chili" and "syrad grädde" are packs of their own.
  static final _ownPack = RegExp(
    r'(?:^|\s)syrad|(?:fra[iî]che|färskost|yogh?urt)\s+'
    r'(?!(?:naturell|lätt|mager|till|för|och|att|som|från|gärna)\b)[a-zåäö]',
  );
  // The bare name may as well be the spice jar.
  static final _mayBeDried = RegExp(
    r'^(?:timjan|oregano|rosmarin|basilika|mynta|salvia|mejram|dragon|majs|'
    r'ärtor)$',
  );
  static final _saysFresh = RegExp(
    r'färsk|kruk|kvist|knipp|bunt|blad|kolv',
    caseSensitive: false,
  );
  static final _spoon = RegExp(r'(?:^|\s|\d)(?:tsk|krm|tesked|kryddmått)');
  static final _fresh = RegExp(r'(?:^|\s)färska?t?\s', caseSensitive: false);

  /// Whether [row] says too little to count on: a choice may be made the
  /// other way, and a tinned or frozen food keeps.
  static bool mayShare(String row) {
    final text = row.toLowerCase();
    return !_choice.hasMatch(text) &&
        !_ownPack.hasMatch(text) &&
        !FoodKeepingWords.saysItKeeps(text);
  }

  /// The name [food] goes by when dishes share it, or null when it is no food
  /// to share. "Färsk persilja" and "persilja" are two registry rows and one
  /// bunch in the shop.
  static String? nameOf(IngredientData food, String row) {
    final isHerb = food.group.startsWith(_herbs);
    if (!isHerb &&
        !_dairy.contains(food.id) &&
        !_groups.any(food.group.startsWith)) {
      return null;
    }
    if (_single.contains(food.id)) return null;
    // "1 tsk koriander" is the spice jar.
    if (isHerb && _spoon.hasMatch(row.toLowerCase()) && !_fresh.hasMatch(row)) {
      return null;
    }
    if (!FoodKeeping.isFresh(food.swedish, ingredientId: food.id)) return null;
    final name = food.swedish
        .toLowerCase()
        .replaceFirst(_fresh, '')
        .replaceAll('fraîche', 'fraiche')
        .trim();
    if (_mayBeDried.hasMatch(name) && !_saysFresh.hasMatch(row)) return null;
    return name;
  }

  static String keyOf(String name) => IngredientIdentity.nameKey(name);

  /// How many of [dishes] hold each food.
  static Map<String, int> count(
    Iterable<Recipe> dishes,
    Map<String, Map<String, String>> foodsById,
  ) {
    final counts = <String, int>{};
    for (final dish in dishes) {
      add(counts, foodsById[dish.id]);
    }
    return counts;
  }

  static void add(
    Map<String, int> counts,
    Map<String, String>? foods, [
    int by = 1,
  ]) {
    for (final key in foods?.keys ?? const <String>[]) {
      counts[key] = (counts[key] ?? 0) + by;
    }
  }

  /// Whether a dish with [foods] is the second with one of them. Never the
  /// third: three dishes of the same food is a dull week, not less waste.
  static bool makesAPair(
    Map<String, String>? foods,
    Map<String, int> counts,
  ) {
    if (foods == null) return false;
    var pairs = false;
    for (final key in foods.keys) {
      final n = counts[key] ?? 0;
      if (n >= 2) return false;
      if (n == 1) pairs = true;
    }
    return pairs;
  }

  /// The food [dish] shares with another of [dishes], named with that dish.
  static SharedFood? sharedBy(
    Recipe dish,
    Iterable<Recipe> dishes,
    Map<String, Map<String, String>> foodsById,
  ) {
    final own = foodsById[dish.id];
    if (own == null) return null;
    for (final MapEntry(:key, :value) in own.entries) {
      for (final other in dishes) {
        if (other.id == dish.id) continue;
        if (foodsById[other.id]?.containsKey(key) ?? false) {
          return SharedFood(food: value, dishTitle: other.title);
        }
      }
    }
    return null;
  }
}

/// A fresh food a dish shares with [dishTitle], for "Varför?".
class SharedFood {
  const SharedFood({required this.food, required this.dishTitle});

  final String food;
  final String dishTitle;

  @override
  bool operator ==(Object other) =>
      other is SharedFood && other.food == food && other.dishTitle == dishTitle;

  @override
  int get hashCode => Object.hash(food, dishTitle);
}
