/// Breaking a pasted line into rows may cost no food: every food word the
/// text gives with its lines as they were written is there afterwards too.
/// The texts are put together at random from a fixed seed.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _foods = [
  'mandel', 'hasselnötter', 'cashewnötter', 'jordnötter', 'räkor', 'lax', //
  'grädde', 'smör', 'parmesan', 'crème fraiche', 'ägg', 'vetemjöl',
  'sesamfrön', 'dijonsenap', 'sojasås', 'selleri', 'salt', 'potatis',
  'gul lök', 'äggplanta', 'olivolja', 'socker',
];
const _amounts = [
  '2 dl', '50 g', '1,5 dl', '1 msk', '3', '2 - 3 dl', '½ tsk', '1 1/2 dl', //
  'ca 200 g', '2 matskedar', '1 paket', '100g', 'lite', 'en nypa',
  '1 förpackning', '4 bitar',
];

/// A is an amount and F a food.
const _shapes = [
  'A F', 'A F', 'A F', 'F A', 'F', 'F (A)', 'F, A', 'F: A', 'A F, hackad', //
  'A hackad F', 'A F till servering', 'A F och F', 'F och F', 'A F + A F',
  'F efter smak',
];
const _signs = [
  ' • ', '\t', '  ', ' 🔸 ', ', ', ' ', ' - ', ' / ', '\t• ', '; ', ' | ', //
  ' · ', ' + ', '. ', '•',
];
const _tops = [
  '', '', 'Kaka ', 'Pasta med F ', 'Fräscha F! ', 'Middag för 4 ', //
  'Så gott med F på en fredag. ', 'Kaka.\n', 'F ',
  'Det här är en rätt med F som alla i familjen älskar ',
];
const _heads = [
  '', '', 'Ingredienser: ', 'Ingredienser\n', 'Ingredienser ', //
  'Du behöver: ', 'Ingredienser (4 port): ',
];
const _parts = ['Sås:', 'Till servering:', 'Deg', 'Topping'];
const _methods = [
  '', '', ' Gör så här: Vispa ihop allt. Grädda i ugnen.', //
  '\nGör så här\nVispa ihop allt.', ' Vispa ihop allt i en skål.',
  ' Tillagning steg för steg: Koka allt.', ' Tips: servera med F.',
  ' Ugnen på 200 grader. Rör ihop och grädda.',
];

class _Texts {
  final _random = Random(20261227);

  T _one<T>(List<T> from) => from[_random.nextInt(from.length)];

  String _filled(String shape) => shape
      .replaceAllMapped(RegExp(r'\bF\b'), (_) => _one(_foods))
      .replaceAllMapped(RegExp(r'\bA\b'), (_) => _one(_amounts));

  late String ingredientList;

  String next() {
    final rows = [
      for (var i = 2 + _random.nextInt(6); i > 0; i--) ...[
        if (_random.nextInt(10) == 0) _one(_parts),
        _filled(_one(_shapes)),
      ],
    ];
    final intro = '${_filled(_one(_tops))}${_one(_heads)}';
    ingredientList = rows.join(_one(_signs));
    final text = '$intro$ingredientList${_filled(_one(_methods))}';
    return _random.nextBool()
        ? text[0].toUpperCase() + text.substring(1)
        : text;
  }
}

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe?> import(String text, {bool breaksLines = true}) async =>
      (await TextImportStrategy(breaksLines: breaksLines).import(text)).recipe;

  Set<String> foodsOf(Recipe? recipe) => {
    for (final row in recipe?.ingredients ?? const <String>[])
      ...PostFoodWords.foodsIn(row),
  };

  test(
    'a serving tip repeated in the title is separate from listed food',
    () async {
      const intro = 'Så gott med äggplanta på en fredag. Ingredienser ';
      const rows =
          '½ tsk ägg, hackad 🔸 2 - 3 dl sojasås + 1 förpackning selleri 🔸 '
          '1 paket olivolja + 2 dl olivolja 🔸 1 1/2 dl socker till servering';
      const tip = 'Tips: servera med äggplanta.';
      final recipe = (await import('$intro$rows $tip'))!;
      expect(
        foodsOf(recipe),
        containsAll(['ägg', 'sojasås', 'selleri', 'olivolja', 'socker']),
      );
      expect(foodsOf(recipe), isNot(contains('äggplanta')));
      expect(recipe.instructions.join(' '), contains(tip));
      final withFood = (await import(
        '$intro$rows + 1 dl jordnötter Tips: servera med jordnötter.',
      ))!;
      expect(foodsOf(withFood), contains('jordnötter'));
    },
  );

  test('no food word is lost in 3000 texts', () async {
    final texts = _Texts();
    final lost = <String>[];
    var broken = 0;
    for (var i = 0; i < 3000; i++) {
      final text = texts.next();
      final before = await import(text, breaksLines: false);
      final after = await import(text);
      if ('${before?.ingredients}' != '${after?.ingredients}') broken++;
      final gone = foodsOf(before).difference(foodsOf(after))
        // "Sås:" is a heading in these texts, and no food.
        ..remove('sås');
      // "crème" is there in "crème fraiche".
      gone.removeWhere(
        (food) =>
            foodsOf(after).any((other) => other.split(' ').contains(food)),
      );
      // What a tip names is no ingredient (BUT-2746), unless a row names it.
      final steps = after?.instructions.join(' ') ?? '';
      if (text.split(' Tips: ') case [
        final list,
        final tip,
      ] when steps.contains('Tips: ')) {
        // A title can repeat a serving idea. Neither is a row. Check the
        // generated rows AND the unbroken list read without the tip, so
        // a real ingredient also named in a tip can never be excused.
        final inList = {
          ...PostFoodWords.foodsIn(texts.ingredientList),
          ...foodsOf(await import(list, breaksLines: false)),
        };
        gone.removeAll(PostFoodWords.foodsIn(tip).toSet().difference(inList));
      }
      if (gone.isNotEmpty) {
        lost.add(
          '$gone: "$text"\n  ${before?.ingredients}\n  ${after?.ingredients}',
        );
      }
    }
    expect(lost, isEmpty, reason: lost.take(10).join('\n'));
    // The comparison says nothing if the texts are read alike.
    expect(broken, greaterThan(1000));
  });

  for (final (text, allergen, moved) in [
    (
      'Ingredienser: 100 g smör  Topping  cashewnötter: 1 1/2 dl  lax 4 bitar',
      'trädnötter',
      '1 ½ dl',
    ),
    (
      'Ingredienser: 2 ägg Jordnötter: 1 dl lite parmesan 3 dl mjölk',
      'jordnötter',
      '1 dl',
    ),
    ('Ingredienser: 2 ägg; Jordnötter: 1 dl; 3 dl mjölk', 'jordnötter', '1 dl'),
    (
      'Ingredienser: 2 ägg • Jordnötter: 1 dl • 3 dl mjölk',
      'jordnötter',
      '1 dl',
    ),
  ]) {
    test('"$text" keeps the food and its amount together', () async {
      final recipe = (await import(text))!;
      final tags = await tagger.generateTags(recipe);

      expect(
        AllergenVerdict.forAllergen(
          recipe.copyWith(tagResult: tags),
          allergen,
        ).effective,
        TriState.contains,
        reason: '${recipe.ingredients}',
      );
      for (final row in recipe.ingredients) {
        expect(row, isNot(startsWith(moved)), reason: '${recipe.ingredients}');
      }
    });
  }
}
