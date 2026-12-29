/// A7 (Pixel 9a test of YouTube imports): a sentence above "Ingredienser:" and
/// the affiliate links under a list are no ingredient rows, and neither fix may
/// lose a food or an allergen that no other row has. The texts are invented.
library;

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/caption_rules_reader.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../test_support/base_unit_test.dart';

const _svList = '''
Ingredienser:
3 dl mjöl
3 ägg
6 dl mjölk
1 msk socker
1 krm salt
''';

const _svSteps = '''

Gör så här:
Vispa ihop allt. Stek i smör.''';

const _enList = '''
Ingredients:
1 1/2 cups almond flour
2 eggs
1 cup milk
1 tbsp sugar
1 tsp baking powder
''';

const _enSteps = '''

Instructions:
1. Whisk everything together.
2. Fry in butter.''';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<Recipe?> read(String text) => CaptionRulesReader().readUnstored(
    text,
    title: 'Titel',
    sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
  );

  List<String> cleaned(String text) => PostTextCleaner.clean(
    text,
  ).split('\n').where((l) => l.trim().isNotEmpty).toList();

  const svRows = [
    '3 dl mjöl',
    '3 ägg',
    '6 dl mjölk',
    '1 msk socker',
    '1 krm salt',
  ];

  group('a sentence above the list with a number in it', () {
    for (final intro in [
      'Budgetvänlig umami-bowl för 4 portioner under 100 kr',
      'Det här receptet ger 18 pannkakor och är perfekt till fredagsmys.',
      'Gör 12 bullar, det tar bara 30 minuter att göra dem',
      'Mjuka och goda pannkakor, klara på 20 minuter',
    ]) {
      test('is no ingredient row: $intro', () async {
        final recipe = await read('Pannkakor\n\n$intro\n\n$_svList$_svSteps');

        expect(recipe, isNotNull);
        expect(recipe!.ingredients, svRows);
      });
    }

    test('in English is no ingredient row either', () async {
      for (final intro in [
        'This makes 12 fluffy pancakes in just 20 minutes.',
        'Budget friendly pancakes for 4 servings under 5 dollars',
      ]) {
        final recipe = await read('Pancakes\n\n$intro\n\n$_enList$_enSteps');

        expect(recipe, isNotNull, reason: intro);
        expect(recipe!.ingredients, [
          '1 ½ cups almond flour',
          '2 eggs',
          '1 cup milk',
          '1 tbsp sugar',
          '1 tsp baking powder',
        ], reason: intro);
      }
    });

    test('that names an allergen the list lacks stays, in either language', () {
      // The only place that says walnuts or peanuts: it must not go quietly.
      expect(
        cleaned(
          'Pannkakor\n\nToppa gärna med 50 g hackade valnötter om du vill\n\n'
          '$_svList$_svSteps',
        ),
        contains('Toppa gärna med 50 g hackade valnötter om du vill'),
      );
      expect(
        cleaned(
          'Pancakes\n\nServe with 2 tbsp peanut butter if you like it rich\n\n'
          '$_enList$_enSteps',
        ),
        contains('Serve with 2 tbsp peanut butter if you like it rich'),
      );
    });

    test('title never masks a missing allergen in the intro line', () {
      expect(
        cleaned(
          'Pannkakor med valnötter\n\n'
          'Toppa gärna med 50 g hackade valnötter om du vill\n\n'
          '$_svList$_svSteps',
        ),
        contains('Toppa gärna med 50 g hackade valnötter om du vill'),
      );
      expect(
        cleaned(
          'Peanut Butter Pancakes\n\n'
          'Serve with 2 tbsp peanut butter if you like it rich\n\n'
          '$_enList$_enSteps',
        ),
        contains('Serve with 2 tbsp peanut butter if you like it rich'),
      );
    });

    test('mid-line measured English & Swedish allergens stay', () {
      expect(
        cleaned(
          'Pancakes\n\nDust with 2 tbsp flour before flipping\n\n'
          'Ingredients:\n2 bananas\n2 eggs\n$_enSteps',
        ),
        contains('Dust with 2 tbsp flour before flipping'),
      );
      expect(
        cleaned(
          'Pannkakor\n\nRör i 1 msk gochujang för extra hetta\n\n'
          '$_svList$_svSteps',
        ),
        contains('Rör i 1 msk gochujang för extra hetta'),
      );
    });

    test('that the list has the allergen of may go', () {
      expect(
        cleaned(
          'Pannkakor\n\nGör 4 portioner av mjölk, ägg och mjöl\n\n'
          '$_svList$_svSteps',
        ),
        isNot(contains('Gör 4 portioner av mjölk, ägg och mjöl')),
      );
    });

    test('that is a row with its amount last stays', () {
      for (final row in [
        'Gurka, 1 st (stor och fin)',
        'Smör 50 g',
        'Smör, ca 2 msk (gärna mer)',
        '2 dl havregryn (gärna fullkorn)',
      ]) {
        expect(
          cleaned('Pannkakor\n\n$row\n\n$_svList$_svSteps'),
          contains(row),
          reason: row,
        );
      }
    });

    test('without a heading over the steps is left as it was', () {
      expect(
        cleaned(
          'Pannkakor\n\nDet här receptet ger 18 pannkakor och är gott\n\n'
          '$_svList\nVispa ihop allt.',
        ),
        contains('Det här receptet ger 18 pannkakor och är gott'),
      );
    });
  });

  group('affiliate links under a list', () {
    test('with the foods of the list are no rows', () async {
      final recipe = await read(
        'Pancakes\n\n$_enList$_enSteps\n\n'
        'Products I use (affiliate links):\n'
        'almond flour - https://amzn.to/3abc\n'
        'Baking powder: https://amzn.to/3def\n'
        'eggs https://a.co/d/ghi\n'
        'milk – https://bit.ly/3jkl\n'
        'My favorite pan - https://amzn.to/3mno\n',
      );

      expect(recipe, isNotNull);
      expect(recipe!.ingredients, [
        '1 ½ cups almond flour',
        '2 eggs',
        '1 cup milk',
        '1 tbsp sugar',
        '1 tsp baking powder',
      ]);
    });

    test('in Swedish are no rows when the list has the foods', () async {
      final recipe = await read(
        'Pannkakor\n\nIngredienser:\n2 dl mandelmjöl\n3 ägg\n2 dl mjölk\n'
        '1 msk honung\n$_svSteps\n\n'
        'Så här gör du länkarna:\n'
        'Mandelmjöl - https://amzn.to/3abc\n'
        'Honung: https://amzn.to/3def\n',
      );

      expect(recipe, isNotNull);
      expect(recipe!.ingredients, [
        '2 dl mandelmjöl',
        '3 ägg',
        '2 dl mjölk',
        '1 msk honung',
      ]);
    });

    test('with a food the list lacks stay: it may be the only mention', () {
      final rows = cleaned(
        'Pancakes\n\n$_enList$_enSteps\n\n'
        'Products I use:\n'
        'peanut butter - https://amzn.to/3abc\n'
        'almond flour - https://amzn.to/3def\n',
      );

      expect(rows, contains('peanut butter - https://amzn.to/3abc'));
      expect(rows, isNot(contains('almond flour - https://amzn.to/3def')));
    });

    test('in Swedish with a food the list lacks stay', () {
      final rows = cleaned(
        'Pannkakor\n\n$_svList$_svSteps\n\n'
        'Jordnötssmör - https://bit.ly/3abc\n'
        'Mjölk - https://amzn.to/3def\n',
      );

      expect(rows, contains('Jordnötssmör - https://bit.ly/3abc'));
      expect(rows, isNot(contains('Mjölk - https://amzn.to/3def')));
    });

    test(
      'never cost a recipe its allergen: the row is read or AI asks',
      () async {
        final recipe = await read(
          'Pancakes\n\n$_enList\n'
          'peanut butter - https://amzn.to/3abc\n'
          'walnuts - https://amzn.to/3def\n'
          '$_enSteps\n',
        );

        // Either the rows are in the recipe, or the rules give the text up.
        if (recipe != null) {
          final text = recipe.ingredients.join(' ').toLowerCase();
          expect(text, contains('peanut'));
          expect(text, contains('walnut'));
        }
      },
    );

    test('that point at a recipe page, or open on an amount, stay', () {
      expect(
        cleaned(
          'Pancakes\n\n$_enList$_enSteps\n\n'
          'almond flour - https://myblog.example.com/almond-flour-bread\n'
          '2 cups almond flour https://amzn.to/3abc\n',
        ),
        containsAll([
          'almond flour - https://myblog.example.com/almond-flour-bread',
          '2 cups almond flour https://amzn.to/3abc',
        ]),
      );
    });

    test('with a number in the label, or a step, stay', () {
      expect(
        cleaned(
          'Pancakes\n\n$_enList$_enSteps\n\n'
          'almond flour 1 kg - https://amzn.to/3abc\n',
        ),
        contains('almond flour 1 kg - https://amzn.to/3abc'),
      );
    });

    test('numbered steps do not count as the amount of a food', () {
      final rows = cleaned(
        'Pancakes\n\nIngredients:\neggs\nmilk\n\n'
        '1. Whisk the almond flour and eggs.\n\n'
        'almond flour - https://amzn.to/3abc\n',
      );

      expect(rows, contains('almond flour - https://amzn.to/3abc'));
    });

    test('plant compounds never mask bare dairy/wheat affiliate links', () {
      expect(
        cleaned(
          'Pancakes\n\nIngredients:\n1 1/2 cups almond flour\n2 cups rice flour\n'
          '1 cup coconut milk\n2 tbsp peanut butter\n1 can coconut cream\n'
          '$_enSteps\n\n'
          'flour - https://amzn.to/1\n'
          'all-purpose flour - https://amzn.to/2\n'
          'plain flour - https://amzn.to/3\n'
          'milk - https://amzn.to/4\n'
          'whole milk - https://amzn.to/5\n'
          'evaporated milk - https://amzn.to/6\n'
          'butter - https://amzn.to/7\n'
          'heavy cream - https://amzn.to/8\n'
          'almond flour - https://amzn.to/9\n',
        ),
        allOf(
          containsAll([
            'flour - https://amzn.to/1',
            'all-purpose flour - https://amzn.to/2',
            'plain flour - https://amzn.to/3',
            'milk - https://amzn.to/4',
            'whole milk - https://amzn.to/5',
            'evaporated milk - https://amzn.to/6',
            'butter - https://amzn.to/7',
            'heavy cream - https://amzn.to/8',
          ]),
          isNot(contains('almond flour - https://amzn.to/9')),
        ),
      );
    });

    test('Swedish plant compounds never mask bare dairy/wheat links', () {
      expect(
        cleaned(
          'Pannkakor\n\nIngredienser:\n2 dl mandelmjöl\n2 dl havremjölk\n'
          '1 dl kokosgrädde\n$_svSteps\n\n'
          'mjöl - https://amzn.to/1\n'
          'mjölk - https://amzn.to/2\n'
          'grädde - https://amzn.to/3\n'
          'mandelmjöl - https://amzn.to/4\n',
        ),
        allOf(
          containsAll([
            'mjöl - https://amzn.to/1',
            'mjölk - https://amzn.to/2',
            'grädde - https://amzn.to/3',
          ]),
          isNot(contains('mandelmjöl - https://amzn.to/4')),
        ),
      );
    });
  });

  test('the source artefact stays a link, never the description', () async {
    final recipe = await read(
      'Pancakes\n\nThis makes 12 fluffy pancakes in just 20 minutes.\n\n'
      '$_enList$_enSteps\n\nalmond flour - https://amzn.to/3abc\n',
    );

    expect(recipe, isNotNull);
    expect(recipe!.core.sourceArtefact?.type, SourceArtefactType.url);
    expect(recipe.core.sourceArtefact?.payload, contains('youtube.com'));
    expect(recipe.description, isEmpty);
  });
}
