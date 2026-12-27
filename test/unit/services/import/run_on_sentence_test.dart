/// A recipe written as running text (BUT-2749): the sentence that lists the
/// ingredients is cut into rows, unless a word of it would be lost. The
/// recipes are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/parsers/recipe_evidence.dart';
import 'package:butlery/services/import/post_text/run_on_sentence.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _runningText = '''
Plommonkaka på en tisdag

I helgen var vi hos mormor och plockade plommon i trädgården.

Du behöver till fyllningen - 6 plommon, 2 msk farinsocker, 0,5 tsk kardemumma och 1 msk smör (till formen).

Du behöver till degen - 100 gram smör, 4 msk socker, 3 dl vetemjöl och 1,5 krm salt.

Du gör - Smöra formen. Dela plommonen och lägg dem i formen. Blanda smör, socker, vetemjöl och salt och smula över plommonen. Grädda i ugnen på 200 grader i 25 minuter.

Jag delade bara 4 plommon till själva fyllningen och lade 2 på toppen, tycker att kakan blir så fin då. Sen bytte jag ut lite av sockret mot honung från grannen. Det går att köpa i vanliga butiker.
''';

String _stew(String soak) =>
    '''
Bönryta med rotsaker

4 portioner
3 dl torkade vita bönor
2 morötter
1 gul lök
1 dl grädde
salt

$soak

Skär morötter och lök i bitar. Fräs allt i lite olja. Häll i grädden och låt koka i 15 minuter.
''';

const _soak =
    'Blötlägg de torkade bönorna i 8-10 timmar eller över natten. Koka dem '
    'sedan i 4 dl vatten i cirka 1 timme. Ett tips är att koka en stor sats '
    'och frysa in resten.';

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe> import(String text) async =>
      (await TextImportStrategy().import(text)).recipe!;

  Future<TriState> verdict(Recipe recipe, String allergen) async =>
      AllergenVerdict.forAllergen(
        recipe.copyWith(tagResult: await tagger.generateTags(recipe)),
        allergen,
      ).effective;

  bool holds(String text, Recipe recipe) => RecipeEvidence.holds(
    pageText: text,
    ingredients: recipe.ingredients,
    steps: recipe.instructions,
  );

  test('a recipe in running text gives a row for each food', () async {
    final recipe = await import(_runningText);

    expect(
      recipe.ingredients,
      containsAllInOrder([
        '6 plommon',
        '2 msk farinsocker',
        '0,5 tsk kardemumma',
        startsWith('1 msk smör'),
        '100 gram smör',
        '4 msk socker',
        '3 dl vetemjöl',
        '1,5 krm salt',
      ]),
    );
    expect(holds(_runningText, recipe), isTrue);
    expect(await verdict(recipe, 'gluten'), TriState.contains);
    expect(await verdict(recipe, 'mjölk'), TriState.contains);
  });

  for (final (filling, last) in [
    (
      'Du behöver till fyllningen - 100 g smör, 2 msk socker och 2 ägg.',
      '2 ägg',
    ),
    (
      'Du behöver till fyllningen - 100 g smör, 2 msk socker och 1 dl mjölk.',
      '1 dl mjölk',
    ),
  ]) {
    test('two parts keep a row each for the same amount, $last', () async {
      final recipe = await import(
        'Kaka på en tisdag\n\n'
        'Du behöver till degen - 100 g smör, 2 msk socker och 3 dl vetemjöl.\n\n'
        '$filling\n\n'
        'Vispa ihop allt i en skål. Grädda i ugnen på 200 grader i 20 minuter.',
      );

      expect(recipe.ingredients, [
        '100 g smör',
        '2 msk socker',
        '3 dl vetemjöl',
        '100 g smör',
        '2 msk socker',
        last,
      ]);
    });
  }

  // No unit here is one the parser cuts out of a line by itself.
  test('two parts keep a row each in English too', () async {
    final recipe = await import(
      'Apple pie on a Tuesday\n\n'
      'You need for the dough - 100 grams of butter, 2 tablespoons of sugar '
      'and 3 cups flour.\n\n'
      'You need for the filling - 100 grams of butter, 2 tablespoons of sugar '
      'and 5 apples.\n\n'
      'Mix everything in a bowl. Bake in the oven for 20 minutes.',
    );

    expect(
      recipe.ingredients.where((r) => r == '100 grams of butter'),
      hasLength(2),
      reason: '${recipe.ingredients}',
    );
  });

  test('one amount is counted once', () {
    for (final (text, count) in [
      ('Koka upp cirka 2 liter vatten', 1),
      ('Koka upp 1 1/2 liter vatten', 1),
      ('Koka upp 2 till 3 liter vatten', 1),
      ('Ta 1 1/2 dl mjölk och ca 3 ägg', 2),
    ]) {
      expect(RunOnSentence.amountsOfFoodIn(text), count, reason: text);
    }
  });

  test('a list that can not be cut is still a recipe', () async {
    const text =
        'Pannkakor hos oss\n\n'
        'Jag tar alltid 2 dl mjölk, 3 dl vetemjöl, 1 krm salt och 50 gram '
        'riven mandel till min smet när vi har gäster.\n\n'
        'Vispa ihop allt i en skål. Stek pannkakorna i smör på medelvärme.';
    final recipe = await import(text);

    expect(recipe.ingredients.join('\n'), contains('mandel'));
    expect(
      holds(text, recipe),
      isTrue,
      reason: '${recipe.ingredients}\n${recipe.instructions}',
    );
  });

  test('a food only a paragraph of the method names is not free', () async {
    final recipe = await import(
      _stew('$_soak Till sist vänder du ner lite pralinén.'),
    );

    expect(await verdict(recipe, 'trädnötter'), isNot(TriState.free));
    expect(await verdict(recipe, 'jordnötter'), isNot(TriState.free));
  });

  // No word list has "zhoug", so the app can not say what it is free of.
  group('is free of nothing, having a food no list knows:', () {
    const rows = '2 dl mjölk, 3 ägg och 1 krm salt';
    for (final line in [
      'Till degen - $rows. Och sist zhoug.',
      'Till degen - $rows. Sedan har vi i zhoug.',
      'Till degen - $rows. och sist zhoug.',
      'Till degen - $rows. "Zhoug" sist.',
      'Till degen - $rows. – Zhoug sist.',
      'Till degen - $rows. 🌿 Zhoug sist.',
      'Till degen - $rows... (zhoug sist)',
      'Till degen - $rows.\u201DZhoug\u201D sist.',
      'Till degen - $rows – zhoug.',
      'Till degen - $rows, zhoug.',
      'Till degen - $rows och zhoug.',
      'Till degen - $rows (och zhoug).',
      'Till degen - $rows + zhoug.',
      'Till degen - $rows till zhoug.',
      'Till degen - $rows, gärna zhoug.',
      'Till degen - $rows (till formen) zhoug.',
      'Till degen och zhoug - $rows.',
      'Till zhoug - $rows.',
      'Zhoug - $rows.',
      'Du behöver zhoug - $rows.',
      'Du behöver till zhougen - $rows.',
      'Till degen - zhoug, $rows.',
    ]) {
      test(line, () async {
        final recipe = await import(
          'Kaka på en tisdag\n\n$line\n\n'
          'Vispa ihop allt i en skål. Grädda i ugnen på 200 grader i 20 '
          'minuter.',
        );

        for (final allergen in ['gluten', 'fisk', 'trädnötter', 'sesam']) {
          expect(
            await verdict(recipe, allergen),
            isNot(TriState.free),
            reason: '${recipe.ingredients}',
          );
        }
      });
    }
  });

  group('a sentence is cut into rows', () {
    for (final (line, rows) in [
      (
        'Till degen: 125 g smör/margarin, 3 msk socker och 2 dl havregryn.',
        ['125 g smör/margarin', '3 msk socker', '2 dl havregryn'],
      ),
      (
        'You need for the filling - 2 to 3 tablespoons mustard, 5 apples and '
            '1 cup flour (sifted).',
        ['2 to 3 tablespoons mustard', '5 apples', '1 cup flour (sifted)'],
      ),
      (
        'Fyllning - 1 tsk socker, salt, 2 ägg',
        ['1 tsk socker', 'salt', '2 ägg'],
      ),
      (
        'Till degen - 2 dl mjölk och socker, 1 msk smör (till formen).',
        ['2 dl mjölk och socker', '1 msk smör (till formen)'],
      ),
    ]) {
      test(line, () => expect(RunOnSentence.rowsIn(line), rows));
    }
  });

  group('is not cut, since a food or its amount could be lost:', () {
    for (final line in [
      'Mandel 50 g, 2 dl mjölk, 3 ägg',
      'Kaka med zhoug - 2 dl mjölk, 3 ägg',
      'Till zhoug 50 g - 2 dl mjölk, 3 ägg',
      'Till zhoug - 2 dl mjölk, 3 ägg',
      'Till degen - 2 dl mjölk och zhoug, 3 ägg.',
      'Till degen - 2 dl mjölk mandel, 3 ägg.',
      'Till degen - 2 dl mjölk till mandeln, 3 ägg.',
      'Till degen - 2 dl mjölk (smält) nötsås, 3 ägg.',
      'Du behöver sås - 2 dl mjölk, 3 ägg',
      'Till jordnötssåsen - 2 dl mjölk, 3 ägg',
      'Till degen - mandel, 50 g hackad, 2 ägg',
      'Till degen - 2 msk olja, torskfilé: 1 1/2 dl, räkor lite',
      'Till degen - 2 ägg, 3 dl mjölk. Och sist mandel.',
      '1 dl grädde eller det som passar, havregrädde, kokosmjölk',
    ]) {
      test(line, () => expect(RunOnSentence.rowsIn(line), isNull));
    }
  });
}
