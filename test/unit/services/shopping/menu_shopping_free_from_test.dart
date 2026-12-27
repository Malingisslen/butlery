/// BUT-2631: a lactose-free, gluten-free or plant-based product keeps its own
/// row on the list and is never covered by the ordinary one at home.
library;

import 'package:clock/clock.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:flutter_test/flutter_test.dart';

RecipeIngredient _dl(double amount, String name, String id) => RecipeIngredient(
  amount: amount,
  unit: 'dl',
  name: name,
  raw: '$amount dl $name',
  ingredientId: id,
);

List<AggregatedShoppingItem> _rows(List<RecipeIngredient> lines) =>
    MenuShoppingAggregator.aggregateForMerge([
      (
        recipe: Recipe(
          core: RecipeCore(
            id: 'r',
            title: 'Test',
            description: '',
            ingredients: [for (final line in lines) line.raw],
            structuredIngredients: lines,
            instructions: const ['x'],
            mealType: 'Middag',
            portions: 4,
          ),
          type: RecipeType.personal,
        ),
        factor: 1,
      ),
    ]).items;

void main() {
  // The ids are the ordinary product's on every line, as recipes saved
  // before BUT-2631 carry them.
  test('the week list keeps ordinary and free-from rows apart', () {
    final rows = _rows([
      _dl(2, 'mjölk', 'milk'),
      _dl(3, 'mjölk (laktosfri)', 'milk'),
      _dl(1, 'laktosfri mjölk', 'milk-lactose-free'),
      _dl(2, 'yoghurt', 'yoghurt'),
      _dl(4, 'Alpro yoghurt', 'yoghurt'),
    ]);

    expect(
      {for (final row in rows) row.name: row.amount},
      {
        'mjölk': 2,
        'mjölk (laktosfri)': 4,
        'yoghurt': 2,
        'Alpro yoghurt': 4,
      },
    );
  });

  test('a letter in a parenthesis keeps its row and is not covered', () {
    final rows = _rows([
      _dl(2, 'grädde', 'cream'),
      _dl(3, 'grädde (L)', 'cream'),
      _dl(1, 'sojasås', 'soy-sauce'),
      _dl(2, 'sojasås (G)', 'soy-sauce'),
    ]);
    expect(
      {for (final row in rows) row.name: row.amount},
      {'grädde': 2, 'grädde (L)': 3, 'sojasås': 1, 'sojasås (G)': 2},
    );

    final pass = MenuShoppingMergePlanner.againstPantry(rows, [
      PantryItem(
        id: 'p',
        ingredientName: 'Sojasås',
        ingredientId: 'soy-sauce',
        quantity: 10,
        unit: 'dl',
        location: PantryLocation.pantry,
        addedAt: clock.now().subtract(const Duration(days: 1)),
      ),
    ]);
    expect(pass.lines.map((l) => l.name), [
      'grädde',
      'grädde (L)',
      'sojasås (G)',
    ]);
    expect(pass.coveredAtHome, ['sojasås']);
  });

  test('ordinary stock at home does not cover a free-from row', () {
    final pass = MenuShoppingMergePlanner.againstPantry(
      _rows([_dl(3, 'mjölk (laktosfri)', 'milk'), _dl(2, 'mjölk', 'milk')]),
      [
        PantryItem(
          id: 'p',
          ingredientName: 'Mjölk',
          ingredientId: 'milk',
          quantity: 10,
          unit: 'dl',
          location: PantryLocation.fridge,
          // Bought yesterday, so fresh food still counts (BUT-2491).
          addedAt: clock.now().subtract(const Duration(days: 1)),
        ),
      ],
    );

    expect(pass.lines.map((l) => l.name), ['mjölk (laktosfri)']);
    expect(pass.coveredAtHome, ['mjölk']);
  });
}
