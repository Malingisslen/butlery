/// A recipe pasted on one line, with bullets, tabs or nothing between its rows,
/// kept only the rows whose unit STAGE 1 knew, and the dropped egg was then
/// shown as FREE. The recipes are invented.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/post_text/run_on_recipe_text.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _rows = [
  '3,5 dl vetemjöl',
  '2,5 teskedar bakpulver',
  '0,5 tesked salt',
  '1 matsked strösocker',
  '3 dl mjölk (valfri sort)',
  '1 ägg',
  '2 matskedar smält smör eller neutral olja',
];

/// As the import writes them: it drops a parenthesis that names no food.
const _read = [
  '3,5 dl vetemjöl',
  '2,5 teskedar bakpulver',
  '0,5 tesked salt',
  '1 matsked strösocker',
  '3 dl mjölk',
  '1 ägg',
  '2 matskedar smält smör eller neutral olja',
];
const _method = 'Gör så här: 1. Blanda allt. 2. Stek i smör.';

String _numbered(List<String> rows) =>
    [for (var i = 0; i < rows.length; i++) '${i + 1}. ${rows[i]}'].join(' ');

final _oneLine = {
  'bullets': 'Fluffiga pannkakor Ingredienser: • ${_rows.join(' • ')} $_method',
  'tabs and bullets':
      'Fluffiga pannkakor\tIngredienser:\t'
      '${_rows.map((r) => '• $r').join('\t')}\t'
      'Gör så här:\t1. Blanda allt.\t2. Stek i smör.',
  'tabs':
      'Fluffiga pannkakor\tIngredienser:\t${_rows.join('\t')}\t'
      'Gör så här:\t1. Blanda allt.\t2. Stek i smör.',
  'nothing': 'Fluffiga pannkakor Ingredienser: ${_rows.join(' ')} $_method',
  'commas': 'Fluffiga pannkakor Ingredienser: ${_rows.join(', ')}. $_method',
  'dashes': 'Fluffiga pannkakor Ingredienser: - ${_rows.join(' - ')} $_method',
  'slashes': 'Fluffiga pannkakor Ingredienser: ${_rows.join(' / ')} $_method',
  'emoji': 'Fluffiga pannkakor Ingredienser: ✅ ${_rows.join(' ✅ ')} $_method',
  'numbers': 'Fluffiga pannkakor Ingredienser: ${_numbered(_rows)} $_method',
  'keycap steps':
      'Fluffiga pannkakor Ingredienser: • ${_rows.join(' • ')} '
      'Gör så här: 1️⃣ Blanda allt. 2️⃣ Stek i smör.',
  'a list on the line of its method':
      'Fluffiga pannkakor\nIngredienser\n${_rows.join(' • ')} $_method',
};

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

  for (final MapEntry(key: name, value: text) in _oneLine.entries) {
    test('one line with $name keeps every row, and egg is CONTAINS', () async {
      final recipe = await import(text);

      expect(recipe.title, 'Fluffiga pannkakor');
      expect(recipe.ingredients, _read);
      expect(recipe.instructions, ['Blanda allt.', 'Stek i smör.']);
      for (final allergen in ['ägg', 'mjölk', 'gluten']) {
        expect(await verdict(recipe, allergen), TriState.contains);
      }
    });
  }

  // With no heading over the list, what stands first may be a row.
  for (final text in [
    'Hasselnötter • 2 dl grädde • 3 ägg\nGör så här\nVispa.',
    'Mandel • 2 ägg • 3 dl mjölk • 1 dl socker',
    'Kaka. Mandel • 2 ägg • 3 dl mjölk • 1 dl socker',
    'Mandel 🔸 2 ägg 🔸 3 dl mjölk 🔸 1 dl socker',
    'Mandel. 2 ägg 3 dl mjölk 1 dl socker 2 dl vetemjöl',
    'Mandel  2 ägg  3 dl mjölk  1 dl socker',
    'Mandel\t2 ägg\t3 dl mjölk\t1 dl socker',
    'Mandel, 2 ägg, 3 dl mjölk, 1 dl socker',
    'Mandel 2 ägg 3 dl mjölk 1 dl socker Gör så här: Vispa ihop allt.',
  ]) {
    test('a food first in the list is a row: "$text"', () async {
      final recipe = await import(text);

      final nut = text.startsWith('Hassel') ? 'hasselnötter' : 'mandel';
      expect(recipe.ingredients.join('\n').toLowerCase(), contains(nut));
      expect(
        await verdict(recipe, 'trädnötter'),
        TriState.contains,
        reason: '${recipe.ingredients}',
      );
      expect(await verdict(recipe, 'ägg'), TriState.contains);
    });
  }

  for (final sign in [' • ', '\t', ' 🔸 ', '  ']) {
    test('a row run together with the title is kept ("$sign")', () async {
      final recipe = await import(
        [
          'Pannkakor 3 ägg',
          '2 dl mjölk',
          '1 dl socker',
          '1 krm salt',
        ].join(sign),
      );

      expect(recipe.ingredients.join('\n'), contains('3 ägg'));
      expect(await verdict(recipe, 'ägg'), TriState.contains);
    });
  }

  test(
    'a page that repeats its title over the list gets no row of it',
    () async {
      final recipe = await import(
        'Kycklingbullar\nIngredienser\nKycklingbullar\n500 g kycklingfärs\n'
        '1 ägg\nGör så här\nRulla bullar av smeten.',
      );

      expect(recipe.ingredients, ['500 g kycklingfärs', '1 ägg']);
    },
  );

  test('a line kept whole does not get the last heading of the list', () async {
    final recipe = await import(
      'Paj\nDet blir gott med 3 ägg, 2 dl mjölk och hasselnötter så klart\n'
      'Ingredienser\n3 dl mjöl\nSås:\n2 dl grädde\n1 msk senap',
    );

    final rows = recipe.structuredIngredients;
    expect(rows.first.raw, contains('hasselnötter'));
    expect(
      [for (final r in rows.take(4)) r.section],
      [null, null, 'Sås', 'Sås'],
    );
  });

  test('a dish over a list with no heading is the title and a row', () async {
    final recipe = await import(
      'Fluffiga pannkakor • ${_rows.join(' • ')} $_method',
    );

    expect(recipe.title, 'Fluffiga pannkakor');
    expect(recipe.ingredients.first.toLowerCase(), 'fluffiga pannkakor');
    expect(recipe.ingredients.skip(1), _read);
    expect(recipe.instructions, ['Blanda allt.', 'Stek i smör.']);
  });

  test('an English recipe on one line keeps every row', () async {
    final recipe = await import(
      'Fluffy pancakes Ingredients: • 2 cups flour • 2 teaspoons baking '
      'powder • 1 pinch of salt • 1 cup milk • 1 egg Instructions: 1. Mix '
      'everything. 2. Fry in a pan.',
    );

    expect(recipe.ingredients, [
      '2 cups flour',
      '2 teaspoons baking powder',
      '1 pinch of salt',
      '1 cup milk',
      '1 egg',
    ]);
    expect(recipe.instructions, ['Mix everything.', 'Fry in a pan.']);
    expect(await verdict(recipe, 'ägg'), TriState.contains);
  });

  test('a list with commas keeps what is said of a row with the row', () async {
    final recipe = await import(
      'Gryta Ingredienser: 1 gul lök, hackad, 2 dl grädde, helst vispgrädde, '
      '3 ägg, salt, lagerblad. Gör så här: Koka allt i en gryta.',
    );

    expect(recipe.ingredients, [
      '1 gul lök, hackad',
      '2 dl grädde, helst vispgrädde',
      '3 ägg',
      'salt',
      'lagerblad.',
    ]);
  });

  test('rows without an amount and the parts of the list are kept', () async {
    final recipe = await import(
      'Tårta Ingredienser: Botten: • 3 dl vetemjöl • hackade rostade '
      'valnötter • en klick smör Kräm: • 2 dl grädde • ägg Gör så här: '
      'Vispa ihop allt i en skål.',
    );

    expect(recipe.ingredients, [
      '3 dl vetemjöl',
      'hackade rostade valnötter',
      'en klick smör',
      '2 dl grädde',
      'ägg',
    ]);
    expect(
      [for (final i in recipe.structuredIngredients) i.section],
      ['Botten', 'Botten', 'Botten', 'Kräm', 'Kräm'],
    );
  });

  // Where a row ends is not known, so the amounts are left where they stand.
  for (final text in [
    'Kaka Ingredienser: Philadelphia 200 g Ägg 2 st Mjöl 3 dl Gör så här: Rör.',
    'Omelett 3 ägg 2 dl mjölk salt Vispa ihop. Stek i en panna.',
    'Kaka 3 dl mjölk 2 ägg 1 dl hasselnötter vispa ihop allt och grädda',
  ]) {
    test('a list in doubt stays as written: "$text"', () async {
      final recipe = await import(text);

      expect(text.toLowerCase(), contains(recipe.ingredients.first));
      // The tagger reads one food of such a row, so the others are named too.
      expect(
        recipe.ingredients.skip(1).where((r) => r.contains(RegExp(r'\d'))),
        isEmpty,
      );
      expect(await verdict(recipe, 'ägg'), isNot(TriState.free));
    });
  }

  for (final row in ['2 ägg till steg 2', 'ägg (steg 2)']) {
    test('"$row" is a row and no method heading', () async {
      final recipe = await import(
        'Kaka\nIngredienser\n3 dl vetemjöl\n$row\nhasselnötter\nGör så här\n'
        'Vispa ihop allt.',
      );

      expect(recipe.ingredients, hasLength(3));
      expect(recipe.ingredients.last, 'hasselnötter');
      expect(await verdict(recipe, 'ägg'), TriState.contains);
    });
  }

  for (final (name, text) in [
    ('a table', 'Mjöl\t3 dl\t180 g\nÄgg\t2 st\t100 g'),
    ('a sentence', 'Blanda alla ingredienser: börja med de torra.'),
    ('a warning', 'Skär sig såsen gör så här: vispa i mer smör.'),
    ('a time', 'Kaka\nTillagning: 30 min\n3 dl mjölk'),
    (
      'a recipe with its line breaks',
      'Kaka\n\nIngredienser:\n3 ägg\n2 - 3 dl mjölk\nsmör / olja\n\n'
          'Gör så här:\n1. Vispa ihop 2 dl mjölk, 3 ägg och 1 krm salt.',
    ),
  ]) {
    test('$name is left alone', () {
      expect(RunOnRecipeText.split(text).text, text);
    });
  }

  test('talk over a list with no heading is no part of a row', () async {
    final recipe = await import(
      'Godaste havrerutorna!!! 😍🤎 Rostad havre, mörk sirap och lite salt '
      'gör dem sega. Baka dem i helgen! 😁 Klicka på SPARA och dela till '
      'någon som ÄLSKAR rutor! 😎 100g smör 3 dl havregryn 1,5 dl sirap 3 msk '
      'kakao 2 msk kallt kaffe Flingsalt Börja med att mixa grynen. Smält '
      'smöret i en kastrull. Rör ihop allt och låt stelna. 😍 #rutor',
    );

    expect(recipe.title, 'Godaste havrerutorna!!!');
    expect(recipe.ingredients, [
      '100 g smör',
      '3 dl havregryn',
      '1,5 dl sirap',
      '3 msk kakao',
      '2 msk kallt kaffe',
      'flingsalt',
    ]);
    expect(recipe.instructions.first, startsWith('Börja med att mixa'));
    expect(await verdict(recipe, 'gluten'), TriState.contains);
    expect(await verdict(recipe, 'mjölk'), TriState.contains);
  });

  test('rows parted by double spaces, with hashtags after them', () async {
    final recipe = await import(
      'Smakar som en burgare 🧀🍔  Ingredienser: 800 g nötfärs  1 gul lök  '
      '3 msk tomatpuré 2 dl grädde  150 g riven cheddar  salt svartpeppar  '
      '#köttfärssås#ost#pasta\n',
    );

    expect(recipe.ingredients, [
      '800 g nötfärs',
      '1 gul lök',
      '3 msk tomatpuré',
      '2 dl grädde',
      '150 g riven cheddar',
      'salt',
      'svartpeppar',
    ]);
  });

  test('an amount of food in the talk is not lost with the talk', () async {
    final recipe = await import(
      'Kaka. Ta fram 2 ägg i god tid! 3 dl vetemjöl 2 dl socker 1 dl mjölk '
      'Gör så här: Vispa ihop allt.',
    );

    expect(await verdict(recipe, 'ägg'), isNot(TriState.free));
  });

  // "till ..." is cut off a row up to the next comma, which may be the one in
  // "1,5 dl": the foods between went, and the amount became ",5 dl".
  test('what a row is for never takes the rows after it along', () async {
    final recipe = await import(
      'Gryta\nIngredienser\n1 burk zorb till såsen 3 ägg 1,5 dl mjölk\n'
      'Gör så här\nVispa ihop allt.',
    );

    expect(
      recipe.ingredients.first,
      '1 burk zorb till såsen 3 ägg 1,5 dl mjölk',
    );
    expect(await verdict(recipe, 'ägg'), isNot(TriState.free));
    expect(await verdict(recipe, 'mjölk'), isNot(TriState.free));
  });

  group('no amount ever changes', () {
    final amount = RegExp(
      r'\d+(?:[.,/]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?|[½¼¾]',
    );
    // The import writes 1/2 as ½.
    List<String> amountsIn(String text) => [
      for (final m in amount.allMatches(text.replaceAll('1/2', '½')))
        m[0]!.replaceAll(' ', ''),
    ]..sort();

    const lists = {
      'decimal commas': [
        '1,5 dl vetemjöl',
        '2,25 dl mjölk',
        '0,5 tsk salt',
        '1,75 msk smör',
        '3 ägg',
      ],
      'decimal points': [
        '1.5 dl vetemjöl',
        '2.5 dl mjölk',
        '3.5 tsk salt',
        '4 ägg',
      ],
      'ranges and fractions': [
        '2 - 3 dl vetemjöl',
        '1/2 dl mjölk',
        '1,5-2 msk smör',
        '½ tsk salt',
        '4 ägg',
      ],
      'purposes': [
        '1 burk grädde till såsen',
        '1,5 dl mjölk',
        '100 g smör till stekning',
        '2,5 dl vetemjöl till kavling',
        '3 ägg',
      ],
      'unknown words': [
        '1,5 dl zorb flim',
        '2 florp',
        '2,5 msk blorb vrinsk',
        '3 ägg',
        '0,5 dl mjölk',
      ],
    };
    const signs = {
      'nothing': ' ',
      'double spaces': '  ',
      'bullets': ' • ',
      'tabs': '\t',
      'slashes': ' / ',
      'dashes': ' - ',
      'commas': ', ',
      'emoji': ' 🔸 ',
      'line breaks': '\n',
    };
    const frames = {
      'headings': ('Rätt Ingredienser: ', ' Gör så här: Vispa ihop allt.'),
      'talk and no heading': (
        'Godaste rätten! 😍 Dela till någon som ÄLSKAR den! 😎 ',
        ' Vispa ihop allt i en skål. Stek på låg värme.',
      ),
      'a title only': ('Rätt ', ''),
    };
    for (final MapEntry(key: list, value: rows) in lists.entries) {
      for (final MapEntry(key: sign, value: between) in signs.entries) {
        for (final MapEntry(key: frame, value: around) in frames.entries) {
          test('$list, parted by $sign, with $frame', () async {
            final text = '${around.$1}${rows.join(between)}${around.$2}';

            expect(
              amountsIn(RunOnRecipeText.split(text).text),
              amountsIn(text),
              reason: 'the split',
            );
            final recipe = await import(text);
            expect(
              amountsIn(recipe.ingredients.join('\n')),
              amountsIn(rows.join('\n')),
              reason: '${recipe.ingredients}',
            );
            expect(await verdict(recipe, 'ägg'), isNot(TriState.free));
            expect(await verdict(recipe, 'mjölk'), isNot(TriState.free));
          });
        }
      }
    }
  });

  // The gate's own recipes with their line breaks taken away.
  for (final MapEntry(key: name, value: sign) in {
    'spaces': ' ',
    'tabs': '\t',
    'bullets': ' • ',
    'slashes': ' / ',
    'emoji': ' 🔸 ',
    'dashes': ' - ',
    'commas': ', ',
  }.entries) {
    test('no recipe of the gate loses an allergen to $name', () async {
      var foods = 0;
      final lost = <String>[];
      final free = <String>[];
      final texts = Directory(
        'test/import_gate/text',
      ).listSync().whereType<File>().where((f) => f.path.endsWith('.txt'));
      for (final file in texts) {
        final gold =
            (jsonDecode(
                      File(
                        file.path.replaceFirst('.txt', '.gold.json'),
                      ).readAsStringSync(),
                    )
                    as Map<String, dynamic>)['ingredients']
                as List;
        final recipe = await import(
          [
            for (final line in file.readAsLinesSync())
              if (line.trim().isNotEmpty)
                line.trim().replaceFirst(RegExp(r'^[•*-]\s*'), ''),
          ].join(sign),
        );
        final read = recipe.ingredients.join('\n').toLowerCase();
        for (final food in gold.cast<Map<String, dynamic>>()) {
          foods++;
          final key = food['key'] as String;
          if (!read.contains(key.toLowerCase())) lost.add(key);
          final allergen = food['allergen'] as String?;
          if (allergen != null &&
              await verdict(recipe, allergen) == TriState.free) {
            free.add('${file.path}: $key');
          }
        }
      }

      expect(foods, greaterThan(200));
      expect(free, isEmpty);
      expect(lost.length, lessThanOrEqualTo(3), reason: '$lost');
    });
  }

  test('long repeated input is answered fast', () {
    for (final unit in [
      '1 ',
      '1 dl mjöl ',
      'Ingredienser: ',
      'Gör så här: ',
      'Sås: 1 dl mjöl ',
      '( ',
      '• ',
      '🥚 ',
      '1. a ',
    ]) {
      final text =
          'Ingredienser: 1 dl a 2 dl b ${unit * (4800 ~/ unit.length)}';
      final watch = Stopwatch()..start();
      RunOnRecipeText.split(text);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)), reason: unit);
    }
  });
}
