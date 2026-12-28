/// BUT-2631: a lactose-free, gluten-free or plant-based product keeps its own
/// row on the list and is never covered by the ordinary one at home.
library;

import 'package:clock/clock.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/pantry/pantry_purchase.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:flutter_test/flutter_test.dart';

RecipeIngredient _dl(double amount, String name, String id) => RecipeIngredient(
  amount: amount,
  unit: 'dl',
  name: name,
  raw: '$amount dl $name',
  ingredientId: id,
);

Recipe _recipe(List<RecipeIngredient> lines) => Recipe(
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
);

List<AggregatedShoppingItem> _rows(List<RecipeIngredient> lines) =>
    MenuShoppingAggregator.aggregateForMerge([
      (recipe: _recipe(lines), factor: 1),
    ]).items;

PantryItem _atHome(String name) => PantryItem(
  id: 'p',
  ingredientName: name,
  quantity: 5000,
  unit: 'dl',
  location: PantryLocation.pantry,
  addedAt: clock.now().subtract(const Duration(days: 1)),
);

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

  // BUT-2760: the row as the recipe page has it, read by the parser and the
  // line cleaner on its way to the list and the pantry.
  group('a written row', () {
    for (final (marked, plain, atHome) in [
      ('2 dl grädde (L)', '1 dl grädde', 'grädde'),
      ('2 dl grädde (l)', '1 dl grädde', 'grädde'),
      ('2 dl sojasås (G)', '1 dl sojasås', 'sojasås'),
      ('2 dl Lgrädde', '1 dl grädde', 'grädde'),
      ('2 dl Lmjölk', '1 dl mjölk', 'mjölk'),
      ('2 dl laktosfri mjölk', '1 dl lmjölk', 'lmjölk'),
      ('2 dl Gpasta', '1 dl pasta', 'pasta'),
      ('2 dl Gmajsmjöl', '1 dl majsmjöl', 'majsmjöl'),
      ('2 dl glass M ekologisk', '1 dl glass', 'glass'),
      ('2 dl pasta (MG)', '1 dl pasta', 'pasta'),
      ('2 dl pasta (MG)', '1 dl pasta (G)', 'pasta (G)'),
      // A letter by itself does not say that the food is free from anything.
      ('2 dl laktosfri mjölk', '1 dl mjölk (l)', 'mjölk (l)'),
      ('2 dl laktosfri grädde', '1 dl grädde (L)', 'grädde (L)'),
      ('2 dl glutenfritt mjöl', '1 dl mjöl (g)', 'mjöl (g)'),
      ('2 dl glutenfri sojasås', '1 dl sojasås (g)', 'sojasås (g)'),
      ('2 dl mjölkfri glass', '1 dl glass m', 'glass m'),
      ('2 dl mjölkfri glutenfri pasta', '1 dl pasta (mg)', 'pasta (mg)'),
      ('2 dl mjölk (l)', '1 dl laktosfri mjölk', 'laktosfri mjölk'),
      ('2 dl Lfri mjölk', '1 dl mjölk', 'mjölk'),
      ('2 dl mjölk (Lfri)', '1 dl mjölk', 'mjölk'),
      ('2 dl Lfri mjölk', '1 dl laktosfri mjölk', 'laktosfri mjölk'),
      ('2 dl laktosfritt smör', '1 dl Lfritt smör', 'Lfritt smör'),
      ('2 dl laktosfri mjölk', '1 dl mjölk (LF)', 'LF mjölk'),
      ('2 dl LF mjölk', '1 dl laktosfri mjölk', 'laktosfri mjölk'),
      ('2 dl mjölk (LF)', '1 dl mjölk', 'mjölk'),
      ('2 dl nötfri choklad', '1 dl choklad (NF)', 'NF choklad'),
      ('2 dl mjölkfri glass', '1 dl glass MF', 'glass MF'),
      ('2 dl pasta MG', '1 dl pasta', 'pasta'),
      ('2 dl MG pasta', '1 dl pasta', 'pasta'),
      ('2 dl (L) mjölk', '1 dl mjölk', 'mjölk'),
      ('2 dl (l.) mjölk', '1 dl mjölk', 'mjölk'),
      ('2 dl (L)(G) pasta', '1 dl pasta (G)', 'pasta (G)'),
      ('2 dl laktosfri mjölk', '1 dl (L) mjölk', 'mjölk (L)'),
    ]) {
      test('"$marked" is not covered by "$atHome"', () {
        final lines = [
          RecipeIngredient.rawOnly(marked),
          RecipeIngredient.rawOnly(plain),
        ];
        final rows = _rows(lines);
        expect(rows.map((r) => r.amount).toSet(), {1, 2});

        final pass = MenuShoppingMergePlanner.againstPantry(rows, [
          _atHome(atHome),
        ]);
        expect(pass.lines.map((l) => l.amount), [2]);

        final toBuy = RecipePantryCheck.check(
          _recipe(lines),
          portions: 4,
          pantry: [_atHome(atHome)],
        ).toBuy;
        expect(toBuy.map((r) => r.amount), [2]);
      });
    }

    test('covers itself, however the letter is cased', () {
      for (final (row, atHome) in [
        ('2 dl grädde (L)', 'grädde (l)'),
        ('2 dl Lgrädde', 'lgrädde'),
        ('2 dl pasta (MG)', 'Pasta (GM)'),
      ]) {
        final pass = MenuShoppingMergePlanner.againstPantry(
          _rows([RecipeIngredient.rawOnly(row)]),
          [_atHome(atHome)],
        );
        expect(pass.lines, isEmpty, reason: row);
      }
    });
  });

  // Saving a recipe reads the letter as the unit: "L grädde" is 1 l grädde.
  test('a saved row without an amount keeps the letter it starts with', () {
    for (final (row, atHome) in [
      ('L grädde', 'grädde'),
      ('(L) grädde', 'grädde'),
      ('l mjölk', 'mjölk'),
      ('G pasta', 'pasta'),
      ('MG pasta', 'pasta'),
      ('pasta MG', 'pasta'),
      ('lite L grädde', 'grädde'),
    ]) {
      final rows = _rows([StructuredIngredientDeriver.derive(row)]);
      expect(rows, hasLength(1), reason: row);
      expect(rows.single.amount, isNull, reason: row);
      final pass = MenuShoppingMergePlanner.againstPantry(rows, [
        PantryItem(
          id: 'p',
          ingredientName: atHome,
          quantity: null,
          unit: '',
          location: PantryLocation.pantry,
          addedAt: clock.now().subtract(const Duration(days: 1)),
        ),
      ]);
      expect(pass.lines, hasLength(1), reason: row);
    }
  });

  test(
    'ticking off an uncertain mark leaves the ordinary and the free one',
    () {
      for (final (bought, atHome) in [
        ('Lfri mjölk', 'mjölk'),
        ('mjölk (Lfri)', 'mjölk'),
        ('Lfritt smör', 'laktosfritt smör'),
        ('mjölk (LF)', 'laktosfri mjölk'),
        ('LF mjölk', 'mjölk'),
        ('pasta MG', 'pasta'),
        ('MG pasta', 'pasta'),
      ]) {
        final change = PantryPurchase.checkOff(
          UnifiedShoppingItem(
            name: bought,
            amount: 1,
            unit: 'dl',
            ingredientId: 'x',
          ),
          [_atHome(atHome).copyWith(ingredientId: 'x')],
          clock.now(),
        );
        expect(change, isNull, reason: '$bought / $atHome');
      }
    },
  );

  test('ticking off "mjölk (l)" does not grow the lactose-free milk', () {
    for (final (bought, atHome) in [
      ('mjölk (l)', 'laktosfri mjölk'),
      ('mjöl (g)', 'glutenfritt mjöl'),
      ('sojasås (g)', 'glutenfri sojasås'),
    ]) {
      final change = PantryPurchase.checkOff(
        UnifiedShoppingItem(name: bought, amount: 1, unit: 'dl'),
        [_atHome(atHome)],
        clock.now(),
      );
      expect(change, isNull, reason: '$bought / $atHome');
    }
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
