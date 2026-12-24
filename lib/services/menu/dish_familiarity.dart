import 'package:butlery/models/recipe_unified.dart';

/// How well the household knows a dish (BUT-2537): [safe] is cooked at least
/// once with nobody under three stars, [fresh] has never been cooked, and
/// [disliked] has a rating under three.
enum DishFamiliarity { fresh, safe, disliked }

abstract final class DishFamiliarities {
  /// A rating under this makes a dish no longer a safe card.
  static const int lowRating = 3;

  /// [eatenIds] are dishes that stood on a day that has passed: nobody may
  /// have pressed "Lagat", but the dish was probably eaten.
  static DishFamiliarity of(
    Recipe recipe, {
    Set<String> eatenIds = const {},
  }) {
    if (_isDisliked(recipe)) return DishFamiliarity.disliked;
    return _isCooked(recipe) || eatenIds.contains(recipe.id)
        ? DishFamiliarity.safe
        : DishFamiliarity.fresh;
  }

  static int countFresh(
    Iterable<Recipe> recipes, {
    Set<String> eatenIds = const {},
  }) => {
    for (final r in recipes)
      if (of(r, eatenIds: eatenIds) == DishFamiliarity.fresh) r.id,
  }.length;

  static bool _isCooked(Recipe recipe) =>
      recipe.lastCookedAt != null || (recipe.core.cookCount ?? 0) > 0;

  static bool _isDisliked(Recipe recipe) {
    final core = recipe.core;
    final average = core.familyAverage;
    return (core.familyLowest ?? lowRating) < lowRating ||
        (core.ownLatestStars ?? lowRating) < lowRating ||
        // A dish rated before the lowest rating was stored has only this.
        (average != null &&
            (core.familyRatingCount ?? 0) > 0 &&
            average < lowRating);
  }
}
