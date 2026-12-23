import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';

/// Which dishes of a section may stay when a re-roll finds nothing to put in
/// their place. They were drawn under the allergies of then; one added since
/// must take them off the screen (BUT-2553).
abstract final class SectionRecheck {
  /// The dishes of [current] that are still in the allergen-safe [pool] and
  /// follow what [wish] keeps out at [section]. A dish that is in neither
  /// [pool] nor [library], such as another person's in a shared menu, is
  /// judged by the same preferences as the pool.
  static Future<List<Recipe>> stillAllowed(
    List<Recipe> current, {
    required String section,
    required List<Recipe> pool,
    required List<Recipe> library,
    required WeekWish wish,
    required OwnProfileReader userService,
    required List<String>? presentMemberIds,
    required bool allergens,
    required bool diets,
  }) async {
    final safe = {for (final r in pool) r.id: r};
    final own = {for (final r in library) r.id};
    var others = [
      for (final r in current)
        if (!safe.containsKey(r.id) && !own.contains(r.id)) r,
    ];
    if (others.isNotEmpty && (allergens || diets)) {
      final (prefs, _) = await MenuPoolPrefs.resolveActive(
        userService,
        presentMemberIds,
      );
      if (allergens) {
        others = MenuPoolPrefs.filterByPrefs(others, prefs, allergens: true);
      }
      if (diets) {
        others = MenuPoolPrefs.filterByPrefs(others, prefs, allergens: false);
      }
    }
    for (final r in others) {
      safe[r.id] = r;
    }
    final meal = mapMealTypeToSlot(section);
    return [
      for (final r in current)
        // The pool's copy carries the tags as they are now.
        if (safe[r.id] case final now? when wish.mayStay(now, meal)) r,
    ];
  }
}
