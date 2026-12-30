/// BUT-2785: weekly allergy choices (`EntryVariant.choice`) are preserved in
/// the recipe page's shopping cart (`PortionLines.toBuy` +
/// `RecipePantryCheck.check`) and in list-mode shopping (`sourceForMenu`),
/// alongside whole-dish and portion swaps.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/cooking/portion_lines.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

const _butterChoiceRow = '50 g smör eller margarin';

Recipe _recipeWithChoice({
  String id = 'r-choice',
  List<String>? ingredients,
  int portions = 4,
}) {
  final rows = ingredients ?? [_butterChoiceRow, '2 dl grädde', '4 dl mjöl'];
  final choiceLine = ChoosableLine(
    index: 0,
    hash: LineChoices.hashOf(rows[0]),
    alternatives: const [
      LineAlternative(
        name: 'smör',
        known: true,
        allergens: {'mjölk'},
        diets: {},
      ),
      LineAlternative(
        name: 'margarin',
        known: true,
        allergens: {},
        diets: {},
      ),
    ],
  );
  final recipe = RecipeFactory.build(
    id: id,
    title: 'Kladdkaka',
    ingredients: rows,
    instructions: const ['Smält smöret.', 'Rör ner resten.'],
    portions: portions,
  );
  recipe.core.tagResult = TagResult(
    tags: const {},
    allergenStatus: const {'mjölk': TriState.contains},
    dietaryStatus: const {},
    coverage: 1.0,
    generatedAt: DateTime(2026, 12, 1),
    generatorVersion: kTagGeneratorVersion,
    lineChoices: LineChoices(
      lines: [choiceLine],
      freeAllergens: const {'mjölk'},
      freeDiets: const {},
    ),
  );
  return recipe;
}

EntryVariant _margarinChoice([String row = _butterChoiceRow]) => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(row),
  chosen: 'margarin',
  kind: EntryVariantKind.choice,
  reasonKey: 'mjölk',
  auto: true,
);

EntryVariant _oatCreamSwap() => EntryVariant(
  ingredientIndex: 1,
  lineHash: LineChoices.hashOf('2 dl grädde'),
  chosen: '2 dl havregrädde',
  kind: EntryVariantKind.swap,
);

PantryItem _pantry(String name, {double? amount, String unit = ''}) =>
    PantryItem(
      id: 'p-$name',
      ingredientName: name,
      quantity: amount,
      unit: unit,
      location: PantryLocation.fridge,
      addedAt: DateTime(2026, 12, 20),
      updatedAt: DateTime(2026, 12, 20),
    );

void main() {
  group('PortionLines.toBuy preserves EntryVariant.choice', () {
    test(
      'replaces choice row with chosen alternative keeping amount and unit',
      () {
        final recipe = _recipeWithChoice();
        final toBuy = PortionLines.toBuy(
          recipe,
          [_margarinChoice()],
          portions: 4,
        );

        expect(toBuy.core.ingredients, [
          '50 g margarin',
          '2 dl grädde',
          '4 dl mjöl',
        ]);
        expect(toBuy.structuredIngredients.first.name, 'margarin');
        expect(toBuy.structuredIngredients.first.amount, 50);
        expect(toBuy.structuredIngredients.first.unit, 'g');
      },
    );

    test(
      'preserves both EntryVariant.choice and EntryVariant.swap together',
      () {
        final recipe = _recipeWithChoice();
        final toBuy = PortionLines.toBuy(
          recipe,
          [_margarinChoice(), _oatCreamSwap()],
          portions: 4,
        );

        expect(toBuy.core.ingredients, [
          '50 g margarin',
          '2 dl havregrädde',
          '4 dl mjöl',
        ]);
      },
    );

    test('whole-dish swap on the same row wins over choice', () {
      final recipe = _recipeWithChoice();
      final oilSwap = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(_butterChoiceRow),
        chosen: '50 g rapsolja',
        kind: EntryVariantKind.swap,
      );
      final toBuy = PortionLines.toBuy(
        recipe,
        [_margarinChoice(), oilSwap],
        portions: 4,
      );

      expect(toBuy.core.ingredients.first, '50 g rapsolja');
    });

    test('preserves choice alongside a portionSwap on another row', () {
      final recipe = _recipeWithChoice(
        ingredients: [_butterChoiceRow, '600 g kycklingfilé', '4 dl ris'],
      );
      final portionSwap =
          EntryVariant(
            ingredientIndex: 1,
            lineHash: LineChoices.hashOf('600 g kycklingfilé'),
            chosen: '480 g halloumi',
            kind: EntryVariantKind.portionSwap,
            reasonKey: 'kött',
          ).sharedBy((
            group: 0,
            self: false,
            names: const ['Elsa'],
            unnamed: 0,
            nth: 1,
            portions: 1,
            total: 4,
          ));

      final toBuy = PortionLines.toBuy(
        recipe,
        [_margarinChoice(), portionSwap],
        portions: 4,
      );

      expect(toBuy.core.ingredients, [
        '50 g margarin',
        '450 g kycklingfilé',
        '120 g halloumi',
        '4 dl ris',
      ]);
    });

    test('handles amount-less choice row', () {
      const row = 'smör eller margarin';
      final recipe = _recipeWithChoice(ingredients: [row, '4 dl mjöl']);
      final toBuy = PortionLines.toBuy(
        recipe,
        [_margarinChoice(row)],
        portions: 4,
      );

      expect(toBuy.core.ingredients.first, 'margarin');
      expect(toBuy.structuredIngredients.first.amount, isNull);
    });
  });

  group('RecipePantryCheck.check preserves EntryVariant.choice and swap', () {
    test(
      'recipe cart path buys margarin instead of smör and scales portions',
      () {
        final recipe = _recipeWithChoice();
        final toBuy = PortionLines.toBuy(
          recipe,
          [_margarinChoice(), _oatCreamSwap()],
          portions: 8,
        );
        final result = RecipePantryCheck.check(toBuy, portions: 8);
        final names = [
          for (final item in result.toBuy) item.name.toLowerCase(),
        ];

        expect(names, contains('margarin'));
        expect(names, contains('havregrädde'));
        expect(names, isNot(contains('smör')));
        expect(names, isNot(contains('grädde')));

        final margarin = result.toBuy.firstWhere(
          (i) => i.name.toLowerCase() == 'margarin',
        );
        expect(margarin.quantity, 100);
        expect(margarin.unit, 'g');
      },
    );

    test(
      'check() with variants directly buys margarin and deducts pantry margarin',
      () {
        final recipe = _recipeWithChoice();
        final variants = [_margarinChoice(), _oatCreamSwap()];

        final withoutPantry = RecipePantryCheck.check(
          recipe,
          portions: 4,
          variants: variants,
        );
        expect(
          withoutPantry.toBuy.map((i) => i.name.toLowerCase()),
          allOf(
            contains('margarin'),
            contains('havregrädde'),
            isNot(contains('smör')),
          ),
        );

        final withMargarinAtHome = RecipePantryCheck.check(
          recipe,
          portions: 4,
          variants: variants,
          pantry: [_pantry('margarin', amount: 100, unit: 'g')],
        );
        expect(
          withMargarinAtHome.toBuy.map((i) => i.name.toLowerCase()),
          isNot(contains('margarin')),
        );
        expect(
          withMargarinAtHome.toBuy.map((i) => i.name.toLowerCase()),
          isNot(contains('smör')),
        );
        expect(
          withMargarinAtHome.coveredAtHome.map((s) => s.toLowerCase()),
          contains('margarin'),
        );
      },
    );
  });

  group(
    'MenuShoppingListGenerator.sourceForMenu preserves choices and swaps',
    () {
      test(
        'derives choices from avoided allergens so list-mode buys margarin',
        () {
          final recipe = _recipeWithChoice();
          final source = MenuShoppingListGenerator.sourceForMenu(
            {
              'middag': [recipe],
            },
            DateTime(2026, 12, 28),
            avoided: UserAllergenPreferences.none.copyWith(
              trackedAllergens: const {'mjölk'},
            ),
          );

          final preview = MenuShoppingListGenerator.preview(
            source,
            const MenuShoppingPantry.read([]),
            const MenuShoppingMergeOptions(),
          );
          final names = [for (final l in preview.lines) l.name.toLowerCase()];
          expect(names, contains('margarin'));
          expect(names, isNot(contains('smör')));
        },
      );

      test(
        'preserves explicit swaps and choices passed in variantsByRecipe',
        () {
          final recipe = _recipeWithChoice();
          final source = MenuShoppingListGenerator.sourceForMenu(
            {
              'middag': [recipe],
            },
            DateTime(2026, 12, 28),
            variantsByRecipe: {
              recipe.id: [_margarinChoice(), _oatCreamSwap()],
            },
          );

          final preview = MenuShoppingListGenerator.preview(
            source,
            const MenuShoppingPantry.read([]),
            const MenuShoppingMergeOptions(),
          );
          final names = [for (final l in preview.lines) l.name.toLowerCase()];
          expect(names, contains('margarin'));
          expect(names, contains('havregrädde'));
          expect(names, isNot(contains('smör')));
          expect(names, isNot(contains('grädde')));
        },
      );
    },
  );
}
