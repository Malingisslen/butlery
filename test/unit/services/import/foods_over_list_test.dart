/// A food named over a list on the list's own line was read as the title alone,
/// and its allergen was then shown as FREE (BUT-2742). The recipes are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/foods_over_list.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _rows = ['2 dl mjölk', '3 dl potatismjöl', '1 dl socker'];

const _signs = {
  'nothing': ' ',
  'double spaces': '  ',
  'emoji': ' 🔸 ',
  'bullets': ' • ',
  'tabs': '\t',
  'commas': ', ',
  'dashes': ' - ',
  'slashes': ' / ',
};

const _ends = [
  '',
  ' Gör så här: Vispa ihop allt.',
  '\nGör så här\nVispa ihop allt.',
];

const _allergens = [
  'jordnötter',
  'trädnötter',
  'mjölk',
  'ägg',
  'skaldjur',
  'fisk',
  'gluten',
  'soja',
  'sesam',
  'senap',
  'selleri',
];

const _madeOf = [
  'choklad',
  'jordnöts',
  'hasselnöts',
  'mandel',
  'lax',
  'tonfisk',
  'räk',
  'ost',
  'ägg',
  'smör',
  'havre',
  'korv',
  'potatis',
  'pesto',
  'oreo',
  'bearnaise',
  'kött',
];

const _dishes = [
  'bollar',
  'kaka',
  'bullar',
  'biffar',
  'bröd',
  'paj',
  'tårta',
  'muffins',
  'gryta',
  'curry',
  'pasta',
  'gratäng',
  'soppa',
  'sås',
  'pizza',
  'glass',
];

const _rowSets = [
  ['1 dl vatten'],
  ['100 g smör', '3 dl havregryn', '3 msk kakao'],
  ['2 dl grädde', '2 ägg', '3 dl vetemjöl'],
  ['400 g laxfilé', '200 g spaghetti'],
  ['200 g räkor', '1 dl majonnäs'],
  ['400 g jordnötter', '200 g mandel', '3 dl vetemjöl'],
  ['400 g falukorv', '2 dl grädde', '2 potatisar'],
  ['1 dl äggfri majonnäs', '2 dl vegansk grädde', '2 dl havremjölk'],
];

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe> import(String text, {bool post = false}) async =>
      (await TextImportStrategy().import(
        text,
        options: {TextImportStrategy.postTextOption: post},
      )).recipe!;

  Future<TriState> verdict(Recipe recipe, String allergen) async {
    final tags = await tagger.generateTags(recipe);
    return AllergenVerdict.forAllergen(
      recipe.copyWith(tagResult: tags),
      allergen,
    ).effective;
  }

  for (final (opening, allergens) in [
    ('Jordnötter.', ['jordnötter']),
    ('Jordnötter. God kaka.', ['jordnötter']),
    ('Rostade jordnötter! Så gott.', ['jordnötter']),
    ('Räkor. Mandel.', ['skaldjur', 'trädnötter']),
    ('Kaka med jordnötter. Så god!', ['jordnötter']),
    ('Kaka. Den här med mandel är så god. Prova den!', ['trädnötter']),
    (
      'En underbart god kaka med mandel som hela familjen älskar',
      ['trädnötter'],
    ),
  ]) {
    test('"$opening" over a list on its line is CONTAINS', () async {
      for (final MapEntry(key: sign, value: between) in _signs.entries) {
        for (final end in _ends) {
          final recipe = await import(
            '$opening$between${_rows.join(between)}$end',
          );
          for (final allergen in [...allergens, 'mjölk']) {
            expect(
              await verdict(recipe, allergen),
              TriState.contains,
              reason: '$allergen, $sign, "$end": ${recipe.ingredients}',
            );
          }
        }
      }
    });
  }

  test('no space after the full stop', () async {
    final recipe = await import(
      'Jordnötter.2 dl mjölk 3 dl potatismjöl Vispa ihop allt i en skål.',
    );

    expect(recipe.ingredients, [
      'jordnötter',
      '2 dl mjölk',
      '3 dl potatismjöl',
    ]);
    expect(await verdict(recipe, 'jordnötter'), TriState.contains);
  });

  // The registry knows no "räksallad", so what is in it is not known.
  for (final (opening, allergen) in [
    ('Den här görs inte på mjöl utan mandel. Så god.', 'trädnötter'),
    ('Krämig räksallad till helgen.', 'skaldjur'),
    ('Mormors nötkaka till kaffet.', 'trädnötter'),
    ('Krämig äggsallad till lunch.', 'ägg'),
    ('Jordnötskakor till fikat.', 'jordnötter'),
  ]) {
    test('"$opening" is never FREE of $allergen', () async {
      for (final between in _signs.values) {
        final recipe = await import('$opening$between${_rows.join(between)}');

        expect(
          await verdict(recipe, allergen),
          isNot(TriState.free),
          reason: '${recipe.ingredients}',
        );
      }
    });
  }

  test('the food comes first, and the rows after it are as before', () async {
    final recipe = await import(
      'En god kaka med mandel som alla älskar  ${_rows.join('  ')} '
      'Gör så här: Vispa ihop allt.',
    );

    expect(recipe.title, 'En god kaka med mandel som alla älskar');
    expect(recipe.ingredients, ['mandel', ..._rows]);
    expect(recipe.instructions, ['Vispa ihop allt.']);
    expect(await verdict(recipe, 'jordnötter'), TriState.free);
  });

  group('no row is added for', () {
    for (final (name, text) in [
      (
        'a title on its own line',
        'Kaka med jordnötter som alla älskar\n${_rows.join('\n')}',
      ),
      (
        'talk on its own line',
        'Kaka\nSå god med jordnötter till.\n${_rows.join('\n')}',
      ),
      (
        'a title over a heading',
        'Kaka med jordnötter Ingredienser: ${_rows.join(', ')}',
      ),
      // Malin 2026-12-22, FO-22.
      (
        'what the text says is in the food',
        'God kaka. Innehåller jordnötter. Så gott. ${_rows.join(' ')}',
      ),
      (
        'a food it is made without',
        'Kaka utan jordnötter. Så god. '
            '${_rows.join(' ')}',
      ),
      (
        'a food it is free of',
        'Mandel- och jordnötsfri kaka. Så god. '
            '${_rows.join(' ')}',
      ),
    ]) {
      test(name, () async {
        expect((await import(text)).ingredients, _rows);
      });
    }

    test("a post's text", () async {
      final recipe = await import(
        'Kaka med jordnötter. Så god! ${_rows.join(' ')}',
        post: true,
      );

      expect(recipe.ingredients.join(' '), isNot(contains('jordnötter')));
    });

    test('a dish whose food is in a row', () async {
      final recipe = await import(
        'Krämig räkgryta till alla. 200 g räkor 2 dl grädde 1 dl vatten',
      );

      expect(recipe.ingredients, ['200 g räkor', '2 dl grädde', '1 dl vatten']);
      expect(await verdict(recipe, 'jordnötter'), TriState.free);
    });
  });

  group('the dish the text is about', () {
    test('is no row in any inflection when the rows have it all', () async {
      final recipe = await import(
        'Godaste chokladbollarna! Så blir den perfekta chokladbollen till. '
        'Ta florsocker istället för strösocker. Dela med en vän som gillar '
        'chokladbollar! 100 g smör 3 dl havregryn 2 dl florsocker 3 msk kakao '
        'Gör så här: Mixa havregrynen. Rulla till bollar.',
      );

      expect(recipe.ingredients, [
        '100 g smör',
        '3 dl havregryn',
        '2 dl florsocker',
        '3 msk kakao',
      ]);
      expect(await verdict(recipe, 'jordnötter'), TriState.free);
      expect(await verdict(recipe, 'mjölk'), TriState.contains);
    });

    for (final (title, rows) in [
      ('Köttbullar', ['500 g nötfärs', '1 ägg', '1 dl ströbröd', '1 dl mjölk']),
      ('Laxpasta', ['300 g laxfilé', '400 g tagliatelle']),
      ('Fiskgryta', ['600 g torskfilé', '1 gul lök']),
      ('Korvstroganoff', ['400 g falukorv', '2 dl grädde']),
      ('Jordnötskakor', ['2 dl jordnötter', '3 dl vetemjöl']),
    ]) {
      test('$title over all that is in it is no row', () {
        expect(FoodsOverList.missingFrom(['$title. Så gott.'], rows), isEmpty);
      });
    }

    for (final (title, rows, food) in [
      ('Chokladbollar', ['3 dl havregryn', '3 msk kakao'], 'chokladbollar'),
      (
        'Chokladbollar',
        ['100 g veganskt smör', '3 msk kakao'],
        'chokladbollar',
      ),
      // Written apart, "havre grädde" is not cream.
      ('Chokladbollar', ['1 dl havre grädde', '3 msk kakao'], 'chokladbollar'),
      ('Jordnötskakor', ['100 g smör', '3 dl vetemjöl'], 'jordnötskakor'),
      ('Mandelkaka', ['100 g smör', '3 dl vetemjöl'], 'mandelkaka'),
      ('Nötkaka', ['100 g smör', '3 dl vetemjöl'], 'nötkaka'),
      ('Köttbullar', ['500 g nötfärs', '1 ägg'], 'Köttbullar'),
      ('Fiskbullar', ['600 g torskfilé', '1 lök'], 'Fiskbullar'),
      ('Caesarsallad', ['1 romansallad', '1 dl parmesan'], 'Caesarsallad'),
    ]) {
      test('$title over $rows is a row', () {
        expect(FoodsOverList.missingFrom(['$title. Så gott.'], rows), [food]);
      });
    }

    test('is dropped only when no allergen goes with it', () async {
      final base = await import('Kaka\nIngredienser\n${_rows.join('\n')}');
      Future<Map<String, TriState>> all(List<String> rows) async {
        final recipe = base.copyWith(
          ingredients: rows,
          structuredIngredients: const [],
        );
        final tags = await tagger.generateTags(recipe);
        return {
          for (final a in _allergens)
            a: AllergenVerdict.forAllergen(
              recipe.copyWith(tagResult: tags),
              a,
            ).effective,
        };
      }

      var dropped = 0;
      for (final rows in _rowSets) {
        final own = await all(rows);
        for (final of in _madeOf) {
          for (final dish in _dishes) {
            if (!DishNameAllergens.addNothing('$of$dish', rows)) continue;
            dropped++;
            final named = await all(['$of$dish']);
            for (final a in _allergens) {
              expect(
                named[a] == TriState.contains && own[a] == TriState.free,
                isFalse,
                reason: '$a in $of$dish over $rows',
              );
            }
          }
        }
      }
      expect(dropped, greaterThan(100));
    });
  });

  test('one food in two inflections is one row', () {
    expect(
      FoodsOverList.missingFrom(
        ['Kaka med mandel. Rosta mandlarna. Räkor! Skala räkorna.'],
        ['2 dl vatten'],
      ),
      ['mandel', 'Räkor'],
    );
  });

  test('"nötter" are not in "nöt"', () {
    expect(FoodsOverList.missingFrom(['Nötter.'], ['500 g nöt']), ['Nötter']);
  });

  test('a food another is put in place of is a row when it has gluten', () {
    expect(
      FoodsOverList.missingFrom(
        ['God kaka. Mandelmjöl istället för vetemjöl.'],
        ['3 dl mandelmjöl'],
      ),
      ['vetemjöl'],
    );
  });

  test('a food is kept with what it is said to be free of', () {
    expect(
      FoodsOverList.missingFrom(
        ['God gluten- och laktosfri pasta med räkor till alla'],
        ['2 dl vatten'],
      ),
      ['gluten- och laktosfri pasta', 'räkor'],
    );
  });

  test('"mandel smör" is not in the butter of a row', () {
    expect(FoodsOverList.missingFrom(['Mandel smör.'], ['100 g smör']), [
      'Mandel smör',
    ]);
  });

  group('a food the text says it is without (BUT-2742)', () {
    // Long enough to read as free of what no row and no sentence names.
    const rows = [
      '2 dl vatten',
      '3 dl potatismjöl',
      '1 dl socker',
      '1 potatis',
    ];
    const foods = {
      'jordnötter': 'jordnötter',
      'trädnötter': 'mandel',
      'mjölk': 'mjölk',
      'ägg': 'ägg',
      'skaldjur': 'räkor',
      'fisk': 'lax',
      'gluten': 'vetemjöl',
      'soja': 'sojasås',
      'sesam': 'sesamfrön',
      'senap': 'senap',
      'selleri': 'selleri',
    };
    const talk = 'Kaka. Mums. Härligt till fikat. Alla gillar den. ';
    const signs = [' ', '  ', ' • ', ' 🔸 ', '\t'];

    test('the rows without the sentence are FREE', () async {
      final recipe = await import('$talk${rows.join(' ')}');
      for (final allergen in foods.keys) {
        expect(await verdict(recipe, allergen), TriState.free);
      }
    });

    for (final said in [
      'Den här kakan är utan X.',
      'Kakan är fri från X.',
      'Den är helt fri från X.',
      'Den innehåller inte X.',
      'Den innehåller inga X!',
      'Saknar X.',
      'Kaka utan några X.',
      'Kaka utan hackade X.',
      'Kaka helt utan citron, lök eller X.',
      'This cake is without X.',
    ]) {
      test('"$said" is no row, and UNKNOWN', () async {
        for (final MapEntry(key: allergen, value: food) in foods.entries) {
          final sentence = said.replaceAll('X', food);
          for (final sign in signs) {
            for (final before in ['', talk]) {
              final recipe = await import(
                '$before$sentence$sign${rows.join(sign)}',
              );
              final reason = '"$before$sentence", "$sign"';
              expect(recipe.ingredients, rows, reason: reason);
              expect(
                await verdict(recipe, allergen),
                TriState.unknown,
                reason: reason,
              );
            }
          }
        }
      });
    }

    for (final said in [
      'Går inte att göra utan jordnötter.',
      'Aldrig utan jordnötter!',
      'Jag gör den aldrig utan jordnötter. Så god.',
      'Inte utan jordnötter!',
      'Tråkig utan jordnötter.',
      'Resten är utan jordnötter.',
      'Kakan är utan mandel med jordnötter.',
      // Under a dish's name only "eller" ends the refused foods.
      'Kaka utan mandel och jordnötter.',
      'Glöm inte jordnötter.',
      'Varför inte jordnötter?',
    ]) {
      test('"$said" is CONTAINS', () async {
        final recipe = await import('$talk$said ${rows.join(' ')}');
        expect(await verdict(recipe, 'jordnötter'), TriState.contains);
      });
    }

    // A comma with no "eller" after it may go on as the list itself.
    test('"utan mandel, jordnötter" stays a row', () async {
      final recipe = await import(
        '${talk}Kakan är utan mandel, jordnötter. ${rows.join(' ')}',
      );
      expect(recipe.ingredients, ['mandel, jordnötter.', ...rows]);
    });

    // Malin 2026-12-22, FO-22: no row. The recipe keeps the sentence.
    for (final said in [
      'Den innehåller jordnötter. Så god.',
      'Kan innehålla spår av jordnötter. Så god.',
      'Utan jordnötter blir den tråkig. Så god.',
      'Kaka utan jordnötter? Det går inte.',
    ]) {
      test('"$said" late in the talk is no row and never FREE', () async {
        final recipe = await import('$talk$said ${rows.join(' ')}');
        expect(recipe.ingredients, rows);
        expect(await verdict(recipe, 'jordnötter'), TriState.unknown);
      });
    }

    test('is a row when another sentence puts it in', () async {
      for (final sign in signs) {
        for (final end in ['', ' Gör så här: Vispa ihop allt.']) {
          final recipe = await import(
            'Kaka\nDen är fri från senap. Toppa med senap!$sign'
            '${rows.join(sign)}$end',
          );
          expect(
            await verdict(recipe, 'senap'),
            TriState.contains,
            reason: '"$sign", "$end": ${recipe.ingredients}',
          );
        }
      }
    });

    test('on a bulleted line under the title', () async {
      final recipe = await import(
        'Kaka\nDen är utan jordnötter. • ${rows.join(' • ')}',
      );
      expect(recipe.ingredients, rows);
      expect(await verdict(recipe, 'jordnötter'), TriState.unknown);
    });

    test('is a row where the recipe may not keep the sentence', () async {
      final recipe = (await TextImportStrategy().import(
        '${talk}Den är utan jordnötter. ${rows.join(' ')}',
        options: {
          TextImportStrategy.postTextOption: true,
          TextImportStrategy.unstoredTextOption: true,
        },
      )).recipe!;
      expect(recipe.description, isEmpty);
      expect(await verdict(recipe, 'jordnötter'), isNot(TriState.free));
    });
  });

  test('"ägg" is not in "äggplanta"', () {
    expect(FoodsOverList.missingFrom(['Ägg.'], ['1 äggplanta']), ['Ägg']);
  });

  test('long repeated input is answered fast', () {
    for (final unit in [
      'utan ',
      'inte ',
      'mandel- ',
      'fri',
      'glutenfri ',
      'ä',
    ]) {
      final watch = Stopwatch()..start();
      FoodsOverList.missingFrom([unit * (4800 ~/ unit.length)], const []);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)), reason: unit);
    }
  });
}
