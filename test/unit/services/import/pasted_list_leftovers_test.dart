/// A pasted list keeps each food in one row of its own: none is dropped, none
/// is said twice and none is added from a tip (BUT-2716, BUT-2746). The recipes
/// are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe?> imported(String text) async =>
      (await TextImportStrategy().import(text)).recipe;

  Future<Recipe> pasted(String text) async => (await imported(text))!;

  Future<List<String>> rowsOf(String text) async => [
    for (final row in (await pasted(text)).ingredients) row.toLowerCase(),
  ];

  Future<TriState> verdict(Recipe recipe, String allergen) async =>
      AllergenVerdict.forAllergen(
        recipe.copyWith(tagResult: await tagger.generateTags(recipe)),
        allergen,
      ).effective;

  group('a food without an amount under a row below the method', () {
    for (final (food, allergen) in [
      ('Lite sojasås', 'soja'),
      ('Lite jordnötssås', 'jordnötter'),
      ('Lite räkor', 'kräftdjur'),
      ('Några räkor', 'kräftdjur'),
      ('Gärna mandel', 'trädnötter'),
    ]) {
      for (final heading in ['', 'Ingredienser\n']) {
        test(
          '"$food" stays, list ${heading.isEmpty ? 'bare' : 'headed'}',
          () async {
            final recipe = await pasted(
              'Fredagsgryta\n\n${heading}500 g potatis\n1 gul lök\n\n'
              'Skala potatisen och koka den mjuk i lättsaltat vatten.\n\n'
              '2 dl grädde\n$food',
            );

            expect(
              recipe.ingredients.map((r) => r.toLowerCase()),
              contains(food.toLowerCase()),
            );
            expect(await verdict(recipe, allergen), TriState.contains);
          },
        );
      }
    }

    test('a step there is still a step', () async {
      final recipe = await pasted(
        'Fredagsgryta\n\n500 g potatis\n1 gul lök\n\n'
        'Skala potatisen och koka den mjuk i lättsaltat vatten.\n\n'
        '2 dl grädde\nRör ner grädden och låt allt puttra en stund.',
      );

      expect(recipe.ingredients, hasLength(3));
      expect(recipe.instructions.join(), contains('Rör ner grädden'));
    });

    test('works in English below the method without catching steps', () async {
      for (final (food, allergen) in [
        ('Soy sauce', 'soja'),
        ('A little soy sauce', 'soja'),
        ('Some peanuts', 'jordnötter'),
      ]) {
        final recipe = await pasted(
          'Friday stew\n\n500 g potatoes\n1 onion\n\n'
          'Peel the potatoes and boil until tender.\n\n'
          '2 dl cream\n$food\nStir in the cream and let simmer.',
        );

        expect(
          recipe.ingredients.map((r) => r.toLowerCase()),
          contains(food.toLowerCase()),
        );
        expect(await verdict(recipe, allergen), TriState.contains);
        expect(recipe.instructions.join(), contains('Stir in the cream'));
      }
    });
  });

  group('light margarine', () {
    for (final said in [
      '(lätt)',
      '(light)',
      '( lätt )',
      '(low fat)',
      '(lätt, laktosfri)',
    ]) {
      test('"margarin $said" is said in its row and has milk', () async {
        final recipe = await pasted(
          'Sockerkaka\n\nIngredienser\n50 g margarin $said\n3 dl vetemjöl\n\n'
          'Gör så här\nVispa ihop allt och grädda i ugnen.',
        );

        expect(recipe.ingredients.first, '50 g margarin $said');
        expect(await verdict(recipe, 'mjölk'), TriState.contains);
      });
    }

    test('is not said of the food after it', () async {
      final rows = await rowsOf(
        'Sockerkaka\n\nIngredienser\n50 g margarin (lätt) eller olja\n'
        '3 dl vetemjöl\n\nGör så här\nVispa ihop allt och grädda i ugnen.',
      );

      expect(rows.first, '50 g margarin (lätt) eller olja');
    });

    // The tagger does not understand "pkt." here, and says so of the row.
    test('hides no amount the tagger cannot read', () async {
      final recipe = await pasted(
        'Kaka\n\nIngredienser\n1 äggplanta\nmargarin (lätt) 1 pkt.\n\n'
        'Gör så här\nVispa ihop allt och grädda i ugnen.',
      );

      expect(recipe.ingredients.last, 'lättmargarin 1 pkt.');
      expect(await verdict(recipe, 'mjölk'), TriState.contains);
      expect(await verdict(recipe, 'jordnötter'), TriState.unknown);
    });

    test('keeps "(unsalted, low fat)" in English pasted recipes', () async {
      final recipe = await pasted(
        'Sponge cake\n\nIngredients\n50 g margarine (unsalted, low fat)\n'
        '2 cups wheat flour\n\nInstructions\nWhisk and bake in the oven.',
      );

      expect(recipe.ingredients.first, '50 g margarine (unsalted, low fat)');
      expect(await verdict(recipe, 'mjölk'), TriState.contains);
    });
  });

  group('a title before "ingredienser" on the same line', () {
    test('brings no row back a second time', () async {
      expect(
        await rowsOf(
          'Fisksoppa Ingredienser räkor 2 dl grädde 400 g torsk 1 gul lök',
        ),
        ['fisksoppa', 'räkor 2 dl grädde 400 g torsk 1 gul lök'],
      );
    });
  });

  group('a list that goes on after a tip', () {
    for (final (tail, food, allergen) in [
      ('servera med bröd Till såsen: sojasås', 'sojasås', 'soja'),
      ('servera med bröd Till servering: räkor', 'räkor', 'kräftdjur'),
      ('servera med bröd Topping: jordnötter', 'jordnötter', 'jordnötter'),
      ('smaklig måltid! Till såsen: sojasås', 'sojasås', 'soja'),
      ('servera med bröd Till såsen sojasås', 'sojasås', 'soja'),
      ('servera med bröd till såsen sojasås', 'sojasås', 'soja'),
      ('servera med bröd. Till såsen sojasås', 'sojasås', 'soja'),
      ('servera med bröd Topping jordnötter', 'jordnötter', 'jordnötter'),
      ('servera med bröd topping jordnötter', 'jordnötter', 'jordnötter'),
      ('servera med bröd lite jordnötter', 'jordnötter', 'jordnötter'),
      ('servera med bröd jordnötter', 'jordnötter', 'jordnötter'),
      ('servera med bröd 🔸 lite jordnötter', 'jordnötter', 'jordnötter'),
      ('servera med bröd. Jordnötter efter smak', 'jordnötter', 'jordnötter'),
      ('servera kallt en näve jordnötter', 'jordnötter', 'jordnötter'),
    ]) {
      test('keeps its food: "$tail"', () async {
        for (final list in [
          'Ingredienser: 400 g torsk 2 dl grädde ',
          'Ingredienser\n400 g torsk\n2 dl grädde\n',
          '400 g torsk • 2 dl grädde ',
          'Kaka 400 g torsk, 2 dl socker. ',
        ]) {
          for (final method in ['', '\n\nGör så här\nVispa ihop allt.']) {
            final recipe = await pasted('${list}Tips: $tail$method');

            expect(
              recipe.ingredients.join('\n').toLowerCase(),
              contains(food),
              reason: '$list$method',
            );
            expect(
              await verdict(recipe, allergen),
              isNot(TriState.free),
              reason: '${recipe.ingredients}',
            );
          }
        }
      });
    }
  });

  // The rows come from the foods beside an amount, read after every line.
  group('a tip under a list that is read last', () {
    for (final (text, foods, allergen) in [
      (
        'Kaka.\nen nypa salt Till servering: 4 bitar selleri\n'
            'Tips: servera med bröd Till såsen: jordnötter',
        ['jordnötter'],
        'jordnötter',
      ),
      (
        'Kaka.\nen nypa salt Till servering: 4 bitar selleri\n'
            'Tips: servera med cashewnötter Till såsen: smör\n\n'
            'Gör så här\nVispa ihop allt.',
        ['smör'],
        'mjölk',
      ),
      (
        'Fräscha socker! Deg; äggplanta efter smak; Topping; 50 g salt\n'
            'Tips: servera med äggplanta Till såsen: smör\n\n'
            'Gör så här\nVispa ihop allt.',
        ['smör'],
        'mjölk',
      ),
      (
        'Fräscha äggplanta! mandel och smör + 100g gul lök\n'
            'Tips: servera med mandel Till såsen: crème fraiche\n\n'
            'Gör så här\nVispa ihop allt.',
        ['crème fraiche'],
        'mjölk',
      ),
      (
        'Middag för 4 Ingredienser\nräkor, lite. jordnötter: lite. '
            'crème fraiche, en nypa. selleri och socker. potatis och vetemjöl '
            'Tips: smaklig måltid! Till servering salt och socker',
        ['salt', 'socker'],
        null,
      ),
    ]) {
      test('keeps its food: "$text"', () async {
        final recipe = await pasted(text);

        for (final food in foods) {
          expect(recipe.ingredients.join('\n').toLowerCase(), contains(food));
        }
        if (allergen != null) {
          expect(await verdict(recipe, allergen), isNot(TriState.free));
        }
      });
    }

    test('is no row when it is plain talk', () async {
      final rows = await rowsOf(
        'Kaka.\nen nypa salt Till servering: 4 bitar selleri\n'
        'Tips: servera med jordnötter.',
      );

      expect(rows.join('\n'), isNot(contains('jordnötter')));
    });

    test('is no row among the steps', () async {
      final rows = await rowsOf(
        'Kaka.\nen nypa salt Till servering: 4 bitar selleri\n\n'
        'Gör så här\nVispa ihop allt.\nTips: servera med bröd, jordnötter.',
      );

      expect(rows.join('\n'), isNot(contains('jordnötter')));
    });
  });

  test('a tip that counts a food is read as rows', () async {
    for (final list in [
      'Ingredienser\n2 dl grädde\n400 g torsk\n',
      'Ingredienser: 2 dl grädde, 400 g torsk ',
    ]) {
      final recipe = await pasted(
        'Fisksoppa\n${list}Tips: servera med två ägg och räkor',
      );

      for (final allergen in ['ägg', 'kräftdjur']) {
        expect(
          await verdict(recipe, allergen),
          TriState.contains,
          reason: '${recipe.ingredients}',
        );
      }
    }
  });

  // A recipe with no rows is free of nothing. One row makes it free of every
  // food in the text that was not read, so a rescue never opens a list.
  group('a text with foods that could not be read is free of none of them', () {
    for (final (text, allergens) in [
      (
        'Gryta Ingredienser: potatis\njordnötter\nsojasås',
        ['jordnötter', 'soja'],
      ),
      (
        'Gryta Ingredienser potatis\njordnötter\nsojasås',
        ['jordnötter', 'soja'],
      ),
      (
        'Gryta\nIngredienser: potatis\njordnötter\nsojasås',
        ['jordnötter', 'soja'],
      ),
      (
        'Gryta Du behöver: potatis\njordnötter\nsojasås',
        ['jordnötter', 'soja'],
      ),
      ('Gryta Ingredienser: potatis\nräkor', ['kräftdjur']),
      ('Fisksoppa\ndijonsenap 2 förpackningar\nlax', ['senap', 'fisk']),
      ('Fisksoppa\ndijonsenap 1 förpackning\nlax', ['senap', 'fisk']),
      ('Fisksoppa\ndijonsenap 1 förp\nlax', ['senap', 'fisk']),
      ('Fisksoppa\n2 matskedar hackad crème fraiche\nlax', ['mjölk', 'fisk']),
      (
        'Pasta med sesamfrön jordnötter•2 matskedar hackad crème fraiche',
        ['mjölk', 'jordnötter', 'sesam'],
      ),
      (
        'Det här är en rätt med mandel som alla i familjen älskar sojasås '
            '1 förpackning, crème fraiche (1 förpackning), parmesan efter '
            'smak, cashewnötter efter smak',
        ['nötter', 'soja', 'mjölk'],
      ),
      (
        'Kaka Ingredienser: jordnötter\n1 gul lök\n'
            'Tips: servera med bröd och äpple',
        ['jordnötter'],
      ),
      (
        'Gryta margarin (lätt)\n- 3 mandel\n- 3 bit hackad räkor\n'
            'Tips: servera med bröd och äpple',
        ['mjölk'],
      ),
      (
        'ingredienser margarin (lätt)\nlax\nlax och tofu. '
            'Tips: smaklig måltid!',
        ['mjölk'],
      ),
      (
        'Fisksoppa pasta\n3 knippen hackad margarin (lätt) Tips: servera med '
            'ris Till såsen: selleri\n\nVispa ihop allt och grädda i ugnen.',
        ['mjölk', 'gluten'],
      ),
    ]) {
      test('"$text"', () async {
        final recipe = await imported(text);

        for (final allergen in allergens) {
          expect(
            recipe == null ? null : await verdict(recipe, allergen),
            isNot(TriState.free),
            reason: '$allergen in ${recipe?.ingredients}',
          );
        }
      });
    }
  });

  // Main read these as unknown only since the tip stood among the rows.
  test('an unknown food in the list is not hidden by moving the tip', () async {
    const gryta =
        'Gryta: Ingredienser: zhoug\n- brie och ägg\n- jordnötter\n'
        'Tips: servera med bröd och äpple';
    const middag =
        'Middag för 4\n4 kruka hackad jordnötter\n- 4 kruka hackad skyr\n'
        '- salt\n- zhoug. Tips: servera med bröd och äpple';
    const kaka =
        'Kaka Ingredienser zhoug. 4 förpackningar hackad skyr. äggplanta, '
        '4 förpackningar Vispa ihop allt i en skål.';
    for (final text in [
      gryta,
      'ingredienser zhoug\n- kesella, 3 kg Tips: servera med bröd och äpple',
      middag,
      kaka,
    ]) {
      final recipe = await pasted(text);

      expect(
        await verdict(recipe, 'sesam'),
        isNot(TriState.free),
        reason: '${recipe.ingredients}',
      );
    }
  });

  group('a dairy food in a list that is hard to part is not lost', () {
    for (final food in [
      'crème fraiche', 'creme fraiche', 'créme fraiche', 'crème fraîche', //
      'cremefraiche', 'smetana', 'kesella', 'kefir', 'skyr', 'fil', 'långfil',
      'yogurt', 'brie', 'camembert', 'gorgonzola', 'burrata', 'paneer',
      'chèvre', 'cheddar', 'gouda', 'gruyère', 'manchego', 'emmentaler',
      'pecorino', 'västerbotten',
    ]) {
      test(food, () async {
        final recipe = await pasted(
          'Middag för 4 Ingredienser\nräkor, lite. jordnötter: lite. '
          '$food, en nypa. selleri och socker. potatis och vetemjöl',
        );

        expect(
          await verdict(recipe, 'mjölk'),
          TriState.contains,
          reason: '${recipe.ingredients}',
        );
      });
    }
  });

  test('the heading "Sås:" does not bring the whole list back', () async {
    expect(
      await rowsOf(
        'Kaka.\nIngredienser: Sås:\t• sesamfrön: 1,5 dl\t• Deg\t• salt: 50 g',
      ),
      ['sesamfrön: 1,5 dl', 'deg', 'salt: 50 g'],
    );
  });

  test(
    'a row the tagger reads piece by piece gets no names after it',
    () async {
      final recipe = await pasted(
        '1 msk sesamfrön till servering · 100 g ägg, hackad',
      );

      expect(recipe.ingredients, hasLength(1));
      for (final allergen in ['sesam', 'ägg']) {
        expect(await verdict(recipe, allergen), TriState.contains);
      }
    },
  );

  group('a tip after the list', () {
    for (final list in [
      '2 dl grädde 400 g torsk 1 gul lök',
      '2 dl grädde, 400 g torsk, 1 gul lök',
      '2 dl grädde • 400 g torsk • 1 gul lök',
      '2 dl grädde\n400 g torsk\n1 gul lök',
    ]) {
      for (final gap in [' ', '\n']) {
        test('is a step: "$list$gap"', () async {
          final recipe = await pasted(
            'Fisksoppa\nIngredienser: $list${gap}Tips: servera med räkor.',
          );

          expect(recipe.ingredients, [
            '2 dl grädde',
            '400 g torsk',
            '1 gul lök',
          ]);
          expect(recipe.instructions, ['Tips: servera med räkor.']);
        });
      }
    }

    test('is a step, and the list goes on under it', () async {
      final recipe = await pasted(
        'Fisksoppa\n\nIngredienser\n2 dl grädde\n400 g torsk\n'
        'Tips: servera med bröd.\n1 gul lök\n\n'
        'Gör så här\nHacka löken och koka allt i tio minuter.',
      );

      expect(recipe.ingredients, ['2 dl grädde', '400 g torsk', '1 gul lök']);
      expect(recipe.instructions, contains('Tips: servera med bröd.'));
    });

    test('is kept when the description is taken', () async {
      final recipe = await pasted(
        '1 1/2 dl crème fraiche - Deg - en nypa grädde - 4 bitar selleri '
        '+ 2 dl cashewnötter Tips: servera med gul lök.',
      );

      expect(recipe.instructions, ['Tips: servera med gul lök.']);
    });

    test('leaves no comma on the row before it', () async {
      final rows = await rowsOf(
        'Fisksoppa\nIngredienser: 2 dl grädde, 400 g torsk, 2 ägg, '
        'Tips: servera med bröd.',
      );

      expect(rows, ['2 dl grädde', '400 g torsk', '2 ägg']);
    });

    for (final tip in [
      'servera med rostat bröd och ost',
      'smaklig måltid!',
      'håller 3 dagar i kylen',
    ]) {
      test('is a step when it is plain talk: "$tip"', () async {
        final recipe = await pasted(
          'Fisksoppa\nIngredienser: 2 dl grädde, 400 g torsk, 2 ägg '
          'Tips: $tip',
        );

        expect(recipe.ingredients, ['2 dl grädde', '400 g torsk', '2 ägg']);
        expect(recipe.instructions.single, startsWith('Tips: '));
      });
    }

    for (final (tip, food) in [
      ('Tips: 1 dl mandel', 'mandel'),
      ('Tips: servera med 1 dl mandel', 'mandel'),
      ('Tips: mandel', 'mandel'),
      ('Tips: rosta nötterna, jordnötter', 'jordnötter'),
      ('Tips: rosta nötterna • jordnötter', 'jordnötter'),
      ('Tip: add a tablespoon of peanut butter', 'peanut butter'),
    ]) {
      test('that may hold a row stays among the rows: "$tip"', () async {
        final rows = await rowsOf(
          'Kaka\nIngredienser: 2 dl socker, 3 dl mjöl, 2 ägg $tip',
        );

        expect(rows.join('\n'), contains(food));
      });
    }
  });
}
