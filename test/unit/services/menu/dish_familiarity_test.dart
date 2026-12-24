import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

Recipe _r({
  DateTime? cooked,
  int? times,
  double? average,
  int? ratings,
  int? lowest,
  int? own,
}) {
  final base = RecipeFactory.build(id: 'r', title: 'r', lastCookedAt: cooked);
  base.core
    ..cookCount = times
    ..familyAverage = average
    ..familyRatingCount = ratings
    ..familyLowest = lowest
    ..ownLatestStars = own;
  return base;
}

void main() {
  final day = DateTime(2026, 12, 1);

  test('never cooked is brand new, cooked once is a safe card', () {
    expect(DishFamiliarities.of(_r()), DishFamiliarity.fresh);
    expect(DishFamiliarities.of(_r(cooked: day)), DishFamiliarity.safe);
    expect(DishFamiliarities.of(_r(times: 1)), DishFamiliarity.safe);
  });

  test('a dish on a passed day counts as cooked', () {
    expect(
      DishFamiliarities.of(_r(), eatenIds: {'r'}),
      DishFamiliarity.safe,
    );
  });

  test('one person under three stars is enough, whatever the average', () {
    expect(
      DishFamiliarities.of(
        _r(cooked: day, average: 4.5, ratings: 4, lowest: 2),
      ),
      DishFamiliarity.disliked,
    );
    expect(
      DishFamiliarities.of(
        _r(cooked: day, average: 4.5, ratings: 4, lowest: 3),
      ),
      DishFamiliarity.safe,
    );
    expect(
      DishFamiliarities.of(_r(cooked: day, own: 2)),
      DishFamiliarity.disliked,
    );
  });

  test('a dish rated before the lowest was stored goes by its average', () {
    expect(
      DishFamiliarities.of(_r(cooked: day, average: 2.5, ratings: 2)),
      DishFamiliarity.disliked,
    );
    expect(
      DishFamiliarities.of(_r(cooked: day, average: 2.5, ratings: 0)),
      DishFamiliarity.safe,
    );
  });

  test('the count leaves out the same dish twice and passed days', () {
    expect(DishFamiliarities.countFresh([_r(), _r()]), 1);
    expect(DishFamiliarities.countFresh([_r()], eatenIds: {'r'}), 0);
  });
}
