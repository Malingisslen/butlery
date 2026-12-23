import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

Recipe _dish(String id, {String meal = 'Middag'}) =>
    RecipeBuilder().withId(id).withTitle(id).withMealType(meal).build();

void main() {
  DishShortfall? count({
    List<Recipe> hidden = const [],
    List<Recipe> pool = const [],
    Set<String> offWish = const {},
    Set<String> inWeek = const {},
    Set<String> offered = const {},
    String meal = 'middag',
  }) => DishShortfall.count(
    hidden: hidden,
    pool: pool,
    meal: meal,
    fitsWish: (r) => !offWish.contains(r.id),
    inWeekIds: inWeek,
    offered: offered,
  );

  test('counts a recipe once, the wish before the week', () {
    final why = count(
      hidden: [_dish('nuts')],
      pool: [_dish('slow'), _dish('slow-and-planned'), _dish('planned')],
      offWish: {'slow', 'slow-and-planned'},
      inWeek: {'slow-and-planned', 'planned'},
    )!;

    expect((why.unsafe, why.offWish, why.inWeek), (1, 2, 1));
  });

  test('leaves out other meals and the dishes on offer', () {
    final why = count(
      hidden: [_dish('muesli', meal: 'Frukost')],
      pool: [
        _dish('smoothie', meal: 'Frukost'),
        _dish('shown'),
      ],
      offered: {'shown'},
    )!;

    expect((why.unsafe, why.offWish, why.inWeek), (0, 0, 0));
  });

  test('a breakfast request never counts dinners, and one that fits does not '
      'hide the shortage', () {
    final why = count(
      meal: 'frukost',
      hidden: [_dish('nuts')],
      pool: [
        _dish('dinner'),
        _dish('bacon', meal: 'Frukost'),
      ],
      offWish: {'bacon'},
    )!;

    expect((why.unsafe, why.offWish, why.inWeek), (0, 1, 0));
  });

  test('names no reason when no recipe was read at all', () {
    expect(count(), isNull);
  });

  test('names no reason while a dish that fits was left out', () {
    expect(count(hidden: [_dish('nuts')], pool: [_dish('fits')]), isNull);
  });
}
