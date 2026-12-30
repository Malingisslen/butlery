/// Which step a swap is written under (BUT-2488): a swap is never left unsaid.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

ShownSwap _swap(String original, String name) => ShownSwap(
  index: 0,
  name: name,
  row: name,
  original: original,
  originalRow: original,
);

void main() {
  bool named(String food, String step) => ShownSwaps.inSteps(
    [step],
    [_swap(food, 'x')],
  ).bySteps.single.isNotEmpty;

  test('finds the food however the step writes it', () {
    for (final (food, step) in [
      ('kycklingfilé', 'Skär kycklingen i bitar.'),
      ('kycklingfiléer', 'Bryn filéerna.'),
      ('vispgrädde', 'Häll i grädden.'),
      ('vetemjöl', 'Rör ner mjölet.'),
      ('gul lök', 'Fräs löken mjuk.'),
      ('smör', 'Stek i smör.'),
      ('nötfärs', 'Tillsätt färsen.'),
      ('morötter', 'Skala morötterna.'),
      ('räkor', 'Vänd ner räkorna.'),
      ('laxfilé', 'Lägg laxfiléerna i en form.'),
    ]) {
      expect(named(food, step), isTrue, reason: '$food: $step');
    }
  });

  test('does not take cooking words or other foods for it', () {
    for (final (food, step) in [
      ('stekfläsk', 'Stek på hög värme.'),
      ('vispgrädde', 'Vispa äggen.'),
      ('kokosmjölk', 'Koka riset.'),
      ('vetemjöl', 'Häll i mjölken.'),
      ('smör', 'Skär upp smörgåsarna.'),
    ]) {
      expect(named(food, step), isFalse, reason: '$food: $step');
    }
  });

  test('a swap no step names is handed back to stand above them', () {
    final cream = _swap('grädde', 'havregrädde');
    final cheese = _swap('ost', 'vegansk ost');
    final said = ShownSwaps.inSteps(
      ['Koka upp grädden.', 'Servera.'],
      [cream, cheese],
    );
    expect(said.bySteps, [
      [cream],
      isEmpty,
    ]);
    expect(said.unplaced, [cheese]);
  });

  group('EntryVariant.choice step reminders (BUT-2785)', () {
    const row = '50 g smör eller margarin';
    final recipe =
        RecipeFactory.build(
            id: 'r-choice-steps',
            title: 'Kaka',
            ingredients: const [row, '2 dl mjöl'],
            instructions: const [
              'Smält smöret i en kastrull.',
              'Rör ner mjölet.',
            ],
            portions: 4,
          )
          ..core.tagResult = TagResult(
            tags: const {},
            allergenStatus: const {'mjölk': TriState.contains},
            dietaryStatus: const {},
            coverage: 1,
            generatedAt: DateTime(2026, 12, 1),
            generatorVersion: kTagGeneratorVersion,
            lineChoices: LineChoices(
              lines: [
                ChoosableLine(
                  index: 0,
                  hash: LineChoices.hashOf(row),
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
                ),
              ],
              freeAllergens: const {'mjölk'},
              freeDiets: const {},
            ),
          );
    final margarin = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(row),
      chosen: 'margarin',
      kind: EntryVariantKind.choice,
      reasonKey: 'mjölk',
      auto: true,
    );

    test(
      'ShownSwaps.all includes choices only when includeChoices is true',
      () {
        expect(ShownSwaps.all(recipe, [margarin]), isEmpty);

        final withChoices = ShownSwaps.all(
          recipe,
          [margarin],
          includeChoices: true,
        );
        expect(withChoices, hasLength(1));
        expect(withChoices.single.name, 'margarin');
        expect(withChoices.single.original, 'smör');
        expect(withChoices.single.isChoice, isTrue);
      },
    );

    test('a step naming smör shows the chosen margarin reminder', () {
      final vm = CookingModeViewModel(
        recipe: recipe,
        weekVariants: [margarin],
      );
      addTearDown(vm.dispose);

      final stepSwaps = vm.stepSwaps;
      expect(stepSwaps.bySteps[0], hasLength(1));
      expect(stepSwaps.bySteps[0].single.name, 'margarin');
      expect(stepSwaps.bySteps[0].single.original, 'smör');
      expect(stepSwaps.bySteps[1], isEmpty);
      expect(stepSwaps.unplaced, isEmpty);
    });

    test('a choice no step mentions is placed in unplaced', () {
      final unmentioned = recipe.copyWith(
        instructions: const ['Blanda alla ingredienser i en bunke.'],
      );
      final vm = CookingModeViewModel(
        recipe: unmentioned,
        weekVariants: [margarin],
      );
      addTearDown(vm.dispose);

      expect(vm.stepSwaps.bySteps.single, isEmpty);
      expect(vm.stepSwaps.unplaced, hasLength(1));
      expect(vm.stepSwaps.unplaced.single.name, 'margarin');
    });

    test('a whole-dish swap on the same row wins over a choice', () {
      final oilSwap = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(row),
        chosen: '50 g rapsolja',
        kind: EntryVariantKind.swap,
      );
      final all = ShownSwaps.all(
        recipe,
        [margarin, oilSwap],
        includeChoices: true,
      );
      expect(all, hasLength(1));
      expect(all.single.isChoice, isFalse);
      expect(all.single.name, 'rapsolja');
    });
  });
}
