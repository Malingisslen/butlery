import 'dart:math';

import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/protein_category.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';

/// Which dishes a place in the week would rather have: cheap ones when the
/// week was asked to be cheap, and ones that use the rest of a fresh food the
/// week already holds (BUT-2495).
class DayPreference {
  const DayPreference({
    this.cheap = false,
    this.freshFoodsById = const {},
    this.foodsInWeek = const {},
  });

  /// From the [others] of the week, the dish being replaced left out.
  DayPreference.beside(
    Iterable<Recipe> others, {
    required ThriftWish thrift,
    this.freshFoodsById = const {},
  }) : cheap = thrift.wantsAnother(others.where(MenuDraw.isCheap).length),
       foodsInWeek = SharedFreshFoods.count(others, freshFoodsById);

  static const none = DayPreference();

  final bool cheap;
  final Map<String, Map<String, String>> freshFoodsById;
  final Map<String, int> foodsInWeek;

  // Beside the up to 3 points for how long ago a dish was cooked.
  double _shareScore(Recipe r) =>
      SharedFreshFoods.makesAPair(freshFoodsById[r.id], foodsInWeek)
      ? (cheap ? 3 : 0.3)
      : 0;
}

/// Picks the dishes offered for an empty menu day (BUT-2497).
///
/// Rules only, over a pool the caller has already made allergen-safe: nothing
/// here decides what is safe to eat, so a recipe the pool let in is never
/// removed or re-judged.
abstract final class DaySuggestionPicker {
  static const int defaultCount = 4;

  /// Up to [count] minus the locked cards, best first.
  ///
  /// A dish scores higher the longer ago it was cooked (never cooked in the middle),
  /// lower when a neighbouring day's [slot] already has the same protein
  /// category, and a random nudge keeps "show others" from repeating itself.
  /// Dishes in [shown] are skipped until nothing else is left. A [preference]
  /// for cheap dishes goes before all of that.
  static List<Recipe> pick({
    required List<Recipe> pool,
    required WeeklyMenuPlan? plan,
    required DayOfWeek day,
    required MealSlot slot,
    required DateTime now,
    List<Recipe> locked = const [],
    Set<String> shown = const {},
    int count = defaultCount,
    Random? random,
    DayPreference preference = DayPreference.none,
  }) {
    final wanted = count - locked.length;
    if (wanted <= 0) return const [];
    final rng = random ?? Random();
    final taken = <String>{
      ...locked.map((r) => r.id),
      ...?plan?.entries.map((e) => e.recipeId),
    };
    final eligible = pool
        .where(
          (r) => !taken.contains(r.id) && fitsMealSlot(r.mealType, slot.name),
        )
        .toList();
    final fresh = eligible.where((r) => !shown.contains(r.id)).toList();
    final candidates = fresh.length >= wanted ? fresh : eligible;

    final neighbourProteins = _neighbourProteins(plan, day, slot, pool);
    final scored =
        [
          for (final r in candidates)
            (
              recipe: r,
              first: preference.cheap && MenuDraw.isCheap(r) ? 1 : 0,
              score:
                  _recencyScore(r, now) +
                  (neighbourProteins.contains(ProteinCategory.categoryOf(r))
                      ? -2.0
                      : 0.0) +
                  preference._shareScore(r) +
                  rng.nextDouble() * 1.5,
            ),
        ]..sort((a, b) {
          final byPrice = b.first.compareTo(a.first);
          return byPrice != 0 ? byPrice : b.score.compareTo(a.score);
        });
    return [for (final s in scored.take(wanted)) s.recipe];
  }

  static double _recencyScore(Recipe r, DateTime now) {
    final cooked = r.lastCookedAt;
    // No date means never cooked, or cooked before dates were kept. In the
    // middle, so new dishes are offered beside the ones not cooked in months
    // rather than before them all (BUT-2537).
    if (cooked == null) return 1.5;
    final days = now.difference(cooked).inDays;
    return (days / 30).clamp(0, 3).toDouble();
  }

  static Set<String?> _neighbourProteins(
    WeeklyMenuPlan? plan,
    DayOfWeek day,
    MealSlot slot,
    List<Recipe> pool,
  ) {
    if (plan == null) return const {};
    final byId = {for (final r in pool) r.id: r};
    final result = <String?>{};
    for (final offset in const [-1, 1]) {
      final i = day.index + offset;
      if (i < 0 || i >= DayOfWeek.values.length) continue;
      for (final e in plan.entriesAt(DayOfWeek.values[i], slot)) {
        final recipe = byId[e.recipeId];
        if (recipe != null) result.add(ProteinCategory.categoryOf(recipe));
      }
    }
    result.remove(null);
    return result;
  }
}
