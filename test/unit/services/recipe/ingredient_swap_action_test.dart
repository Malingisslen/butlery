// BUT-2557: Ångra after a swap puts back the exact line and the structured
// entry it had, and leaves a line that has been changed since alone.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/ingredient_swap_action.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/ingredient_swap_service.dart';

const _swap = IngredientSubstitution(name: 'havregrädde', ratio: 0.75);

// Nothing deriving from the line alone would give this note or section.
const _cream = RecipeIngredient(
  amount: 2,
  unit: 'dl',
  name: 'vispgrädde',
  raw: '2 dl  vispgrädde',
  note: 'kall',
  section: 'Sås',
);

Recipe _recipe() =>
    RecipeFactory.build(
      id: 'r1',
      ingredients: ['500 g köttfärs', '2 dl  vispgrädde'],
    ).copyWith(
      structuredIngredients: const [
        RecipeIngredient(
          amount: 500,
          unit: 'g',
          name: 'köttfärs',
          raw: '500 g köttfärs',
          section: 'Sås',
        ),
        _cream,
      ],
    );

void main() {
  late InMemorySwapRecipeService service;
  late Recipe recipe;

  setUp(() {
    recipe = _recipe();
    service = InMemorySwapRecipeService(recipe);
  });

  Future<IngredientSwapUndo?> apply({int index = 1}) => applyIngredientSwap(
    service,
    recipe: recipe,
    index: index,
    swap: _swap,
  );

  test('saves the scaled line on that index only', () async {
    expect(await apply(), isNotNull);

    expect(service.stored.ingredients, [
      '500 g köttfärs',
      '1 ½ dl havregrädde',
    ]);
    expect(service.stored.structuredIngredients[1].name, 'havregrädde');
    expect(service.stored.structuredIngredients[1].section, 'Sås');
  });

  test('undo restores the line and the structured entry', () async {
    final undo = await apply();

    expect(await undo!(), isTrue);

    expect(service.stored.ingredients, recipe.ingredients);
    final entry = service.stored.structuredIngredients[1];
    expect(entry.raw, _cream.raw);
    expect(entry.name, 'vispgrädde');
    expect(entry.amount, 2);
    expect(entry.unit, 'dl');
    expect(entry.note, 'kall');
    expect(entry.section, 'Sås');
  });

  test('undo leaves a line that was changed after the swap', () async {
    final undo = await apply();
    await service.updateIngredient('r1', 1, '3 dl mjölk');
    final saves = service.saveCalls;

    expect(await undo!(), isFalse);

    expect(service.stored.ingredients[1], '3 dl mjölk');
    expect(service.saveCalls, saves);
  });

  test('a refused undo answers false', () async {
    final undo = await apply();
    service.saves = false;

    expect(await undo!(), isFalse);
    expect(service.stored.ingredients[1], '1 ½ dl havregrädde');
  });

  test('a refused save offers no undo', () async {
    service.saves = false;

    expect(await apply(), isNull);
    expect(service.stored.ingredients, recipe.ingredients);
  });

  test('a line changed elsewhere since it was picked is not written', () async {
    await service.updateIngredient('r1', 1, '3 dl mjölk');
    final saves = service.saveCalls;

    await expectLater(apply(), throwsA(isA<IngredientLineChanged>()));
    expect(service.saveCalls, saves);
  });

  test('an index outside the recipe writes nothing', () async {
    final stale = throwsA(isA<IngredientLineChanged>());
    await expectLater(apply(index: 2), stale);
    await expectLater(apply(index: -1), stale);
    expect(service.saveCalls, 0);
  });
}
