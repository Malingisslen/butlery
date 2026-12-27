/// A food that stands in a list pasted on one line is in a row afterwards,
/// whichever way it is written and wherever in the list it stands. A food that
/// is lost shows its allergen as FREE. The recipes are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _food = 'mandel';

const _shapes = [
  // The food first.
  '$_food 50 g', '$_food 1 dl', '$_food 1,5 dl', '$_food 1 1/2 dl',
  '$_food 2-3 dl', '$_food ca 50 g', '$_food 3 st', '$_food 50',
  '$_food (50 g)', '$_food, 50 g', '$_food: 50 g', '$_food 50 g hackad',
  // The amount first, or none.
  '50 g $_food', '1 dl $_food', '3 $_food', 'lite $_food', _food,
  'hackad $_food', '$_food och kokos', '$_food, kokos',
  // A title or talk before it, or another row after it.
  'Kaka med $_food', 'Kaka med $_food!', 'Kaka med $_food 50 g',
  'Kaka $_food 50 g', 'Kaka 50 g $_food', 'Kaka 3 $_food', 'Kaka. $_food',
  'Kaka. $_food 50 g', 'Kaka! 50 g $_food', 'Kaka 4 port $_food 50 g',
  '$_food 50 g socker', '$_food 2 msk olja', '$_food 2 citroner',
  '$_food för 4 personer',
  'En underbart god kaka som alla älskar $_food 50 g',
  'En underbart god kaka som alla älskar 50 g $_food',
  'En underbart god kaka som alla älskar. $_food',
  _longTalk,
];
const _longTalk = 'En underbart god kaka med $_food som hela familjen älskar';

const _others = ['2 citroner', '3 dl vatten', '1 dl socker', '1 krm salt'];

const _signs = {
  'bullets': ' • ',
  'tabs': '\t',
  'tabs and bullets': '\t• ',
  'double spaces': '  ',
  'emoji': ' 🔸 ',
  'commas': ', ',
  'nothing': ' ',
  'dashes': ' - ',
  'slashes': ' / ',
};

const _frames = {
  'no heading': ('', ''),
  'a list heading': ('Ingredienser: ', ''),
  'a title and both headings': (
    'Söndagskaka Ingredienser: ',
    ' Gör så här: Vispa ihop allt.',
  ),
  'a method heading': ('', ' Gör så här: Vispa ihop allt.'),
  'a method heading below': ('', '\nGör så här\nVispa ihop allt.'),
  'a title above': ('Söndagskaka\n', ''),
  'a title and a heading above': (
    'Söndagskaka\nIngredienser\n',
    '\nGör så här\nVispa ihop allt.',
  ),
};

/// Talk over a list that no sign parts is not read, as on lines of its own.
bool _isTalkOnly(String shape, int at, String sign, String frame) =>
    shape == _longTalk &&
    at == 0 &&
    const {'double spaces', 'emoji'}.contains(sign) &&
    const {'no heading', 'a method heading'}.contains(frame);

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe> import(String text) async =>
      (await TextImportStrategy().import(text)).recipe!;

  Future<TriState> verdict(Recipe recipe, String allergen) async {
    final tags = await tagger.generateTags(recipe);
    return AllergenVerdict.forAllergen(
      recipe.copyWith(tagResult: tags),
      allergen,
    ).effective;
  }

  for (final shape in _shapes) {
    test('"$shape" is in a row wherever it stands', () async {
      final lost = <String>[];
      for (final at in [0, 2, 4]) {
        final list = [..._others]..insert(at, shape);
        for (final MapEntry(key: sign, value: between) in _signs.entries) {
          for (final MapEntry(key: frame, value: around) in _frames.entries) {
            if (_isTalkOnly(shape, at, sign, frame)) continue;
            final text = '${around.$1}${list.join(between)}${around.$2}';
            final rows = (await import(text)).ingredients;
            if (!rows.join('\n').toLowerCase().contains(_food)) {
              lost.add('$sign, $frame: "$text" -> $rows');
            }
          }
        }
      }
      expect(lost, isEmpty, reason: lost.join('\n'));
    });
  }

  for (final (text, row, allergen) in [
    (
      'Mandel 50 g • 2 ägg • 3 dl mjölk • 1 dl socker',
      'mandel 50 g',
      'trädnötter',
    ),
    (
      'Mandel 50 g\t2 ägg\t3 dl mjölk\t1 dl socker',
      'mandel 50 g',
      'trädnötter',
    ),
    (
      'Jordnötter 1 dl • 2 ägg • 3 dl mjölk • 1 dl socker',
      'jordnötter 1 dl',
      'jordnötter',
    ),
    (
      'Jordnötter 1 dl\t2 ägg\t3 dl mjölk\t1 dl socker',
      'jordnötter 1 dl',
      'jordnötter',
    ),
    // Between bullets, with the amount on a line of its own.
    (
      'Paj Ingredienser: 2 ägg • Räkor: 1 1/2 dl • 3 dl mjölk',
      'räkor',
      'skaldjur',
    ),
    // One row that no sign parts is kept whole.
    (
      'Paj\n2 msk olja, 3 mandel i bitar, torskfilé: 1 1/2 dl, räkor lite',
      'räkor',
      'fisk',
    ),
  ]) {
    test('"$text" keeps "$row", and $allergen is not FREE', () async {
      final recipe = await import(text);

      expect(recipe.ingredients.join('\n').toLowerCase(), contains(row));
      expect(
        await verdict(recipe, allergen),
        isNot(TriState.free),
        reason: '${recipe.ingredients}',
      );
    });
  }

  group('an amount after its food stays with it, parted by', () {
    const lists = [
      ['3 dl mjölk', 'Mandel 50 g', 'fetaost', '2 ägg'],
      ['2 ägg', 'Jordnötter 1 dl', 'lite parmesan'],
      ['Mandel 50 g', '2 ägg', 'fetaost 100 g', '3 dl mjölk'],
      ['2 ägg', 'cashewnötter: 1 1/2 dl', 'hackad persilja', '1 dl olja'],
      ['3 dl mjölk', 'mandel 1 förpackning', '2 ägg', '1 dl olja'],
    ];
    const moved = [
      '50 g',
      '1 dl lite',
      '100 g',
      '1 ½ dl',
      '1 1/2 dl',
      '1 förp',
    ];
    const parting = {..._signs, 'semicolons': '; ', 'full stops': '. '};
    for (final MapEntry(key: sign, value: between) in parting.entries) {
      test(sign, () async {
        for (final list in lists) {
          for (final head in [
            'Ingredienser: ',
            'Paj ',
            'Paj\nIngredienser\n',
          ]) {
            final text = '$head${list.join(between)}';
            final rows = (await import(text)).ingredients;
            for (final row in rows) {
              expect(
                moved.any(
                  (m) => row.replaceAll(RegExp('[-;/.] '), '').startsWith(m),
                ),
                isFalse,
                reason: '"$text" -> $rows',
              );
            }
          }
        }
      });
    }

    // These signs also say where each row ends.
    for (final between in [' - ', ' / ', '; ', ' • ', '\t']) {
      test('"$between" gives every row its own amount', () async {
        final recipe = await import(
          'Ingredienser: ${lists.first.join(between)}',
        );

        expect(recipe.ingredients, [
          '3 dl mjölk',
          'mandel 50 g',
          'fetaost',
          '2 ägg',
        ]);
      });
    }
  });

  test('salt without an amount does not keep a list from being cut', () async {
    final recipe = await import(
      'Ingredienser: 3 dl mjölk 100 g smör salt 2 dl vetemjöl 2 ägg',
    );

    expect(recipe.ingredients, [
      '3 dl mjölk',
      '100 g smör',
      'salt',
      '2 dl vetemjöl',
      '2 ägg',
    ]);
  });

  test('a food that only ends like another is not taken for it', () async {
    final recipe = await import(
      'Paj Ingredienser: 1 äggplanta, 2 dl mjölk, 1 dl socker, ägg: 3 st',
    );

    expect(await verdict(recipe, 'ägg'), isNot(TriState.free));
  });

  // Amounts of several digits say a list stands over the verb, too.
  test('the first step is not part of the last row', () async {
    final recipe = await import(
      'Sås Ingredienser: 1,5 dl grädde 100 g smör 250 g mandel Vispa ihop '
      'allt i en skål.',
    );

    expect(recipe.ingredients, ['1,5 dl grädde', '100 g smör', '250 g mandel']);
    expect(recipe.instructions, ['Vispa ihop allt i en skål.']);
  });

  test('talk on a line of its own is no row', () async {
    final recipe = await import(
      'Gryta\nJag bygger alltid min gryta i ordningen lök, köttfärs och rostad '
      'mandel hela vägen upp i ugnen på 200 grader i ca 40-45min.\n'
      'Ingredienser\n500 g köttfärs\n1 gul lök\n2 dl grädde',
    );

    expect(recipe.ingredients.join('\n'), isNot(contains('Jag bygger')));
  });
}
