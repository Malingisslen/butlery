/// A sentence with one amount in it lists more foods than that one (BUT-2754).
/// Read through the import and the tagger, since the harm is a recipe shown as
/// free of a food its text puts in. The recipes are invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../import_gate/tag_gate.dart';

const _rows = ['500 g potatis', '2 morötter', '1 gul lök'];
final _list = _rows.join('\n');
const _method = 'Skär potatisen och koka i 20 minuter. Servera genast.';

/// Where in a recipe the sentence can stand.
final Map<String, String Function(String)> _places = {
  'over the list': (s) => 'Vardagsgryta\n\n$s\n\n$_list\n\n$_method',
  'under the list': (s) => 'Vardagsgryta\n\n$_list\n\n$s\n\n$_method',
  'among the rows': (s) =>
      'Vardagsgryta\n\nIngredienser\n500 g potatis\n2 morötter\n$s\n'
      '1 gul lök\n\nGör så här\n$_method',
  'among the steps': (s) =>
      'Vardagsgryta\n\nIngredienser\n$_list\n\nGör så här\n'
      'Skär potatisen och koka i 20 minuter.\n$s\nServera genast.',
};

void main() {
  late TaggingService tagger;
  setUpAll(() async => tagger = (await buildTagger()).tagger);

  Future<Recipe> import(String text) async {
    final read = (await TextImportStrategy().import(text)).recipe!;
    return read.copyWith(tagResult: await tagger.generateTags(read));
  }

  TriState verdict(Recipe recipe, String allergen) =>
      AllergenVerdict.forAllergen(recipe, allergen).effective;

  final cases = {
    'Jag tar alltid 1 msk senap, selleri och grädde i min gryta.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Jag tar alltid 1 msk senap, lite riven selleri och en skvätt grädde.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Selleri, grädde och 1 msk senap brukar jag ta i.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Jag tar alltid 1 msk senap (och selleri och grädde) i min gryta.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Jag tar alltid 1 msk senap/selleri/grädde i min gryta.': [
      'senap', 'selleri', 'mjölk', //
    ],
    for (final rest in [
      '1 msk senap, selleri och grädde om du har.',
      '1 msk senap, selleri och grädde som jag gillar.',
      '1 msk senap, selleri och grädde så blir det gott.',
      '1 msk senap, selleri, inte för mycket, och grädde.',
      '1 msk senap, sedan selleri och grädde.',
      '1 msk senap, den goda sellerin och grädde.',
      '1 msk senap, selleri och sen grädde.',
      '1 msk. senap, selleri och grädde i min gryta.',
      '1 msk senap, ev. selleri och grädde.',
      '1 msk senap, t.ex. selleri och grädde.',
      '1 msk senap i grytan tillsammans med selleri och grädde.',
      '1 msk senap, inte bara selleri utan även grädde.',
      'en msk senap, selleri och grädde.',
      'någon msk senap, selleri och grädde.',
      'en riktigt god klick grädde, selleri och senap.',
      'en god klick grädde, selleri och senap.',
      '1 msk senap, det går inte att hoppa över selleri och grädde.',
      '1 msk senap, ej att förglömma selleri och grädde.',
      '1 msk senap, sen kan man inte vara utan selleri och grädde.',
      '1 msk senap, aldrig utan selleri och grädde.',
      '1 msk senap, använd inte mindre än selleri och grädde.',
      'en halv dl grädde, selleri och senap.',
      '1 msk senap, selleri el. grädde.',
      '1 msk senap el. liknande, selleri och grädde.',
      '1 msk senap, inkl. selleri och grädde.',
      '1 msk senap, fint hack. selleri och grädde.',
      '1 msk. Dijonsenap, selleri och grädde.',
      '1 msk.senap, selleri och grädde.',
      '1 msk senap utan socker tillsammans med selleri och grädde.',
      '1 dl mjölk utan laktos och selleri och senap.',
      '1 msk senap, inte för mycket selleri, och grädde.',
      '1 msk senap, varför inte lite selleri och grädde?',
      '1 msk senap, och glöm inte grädden eller sellerin.',
    ])
      'Jag tar alltid $rest': ['senap', 'selleri', 'mjölk'],
    for (final rest in [
      'inte selleri men grädde eller smör.',
      'aldrig selleri, bara grädde eller smör.',
      'och om du inte har selleri går grädde bra.',
      'inte selleri utan grädde.',
    ])
      'Jag tar alltid 1 msk senap, $rest': ['senap', 'mjölk'],
    'Jag tar alltid två ägg, selleri och grädde.': [
      'ägg', 'selleri', 'mjölk', //
    ],
    'Selleri, grädde och senap, 1 msk, brukar jag ta i.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Jag tar alltid 2 ägg, selleri och grädde i min gryta.': [
      'ägg', 'selleri', 'mjölk', //
    ],
    'Jag tar en matsked senap, selleri och grädde i min gryta.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'I always use 1 tbsp mustard, celery and cream in my stew.': [
      'senap', 'selleri', 'mjölk', //
    ],
    'Jag har i 50 g parmesan, basilika och jordnötter.': [
      'mjölk', 'jordnötter', //
    ],
  };
  for (final MapEntry(key: sentence, value: allergens) in cases.entries) {
    for (final MapEntry(key: place, value: recipeWith) in _places.entries) {
      // Among the steps only an amount the import reads there opens a list.
      if (place == 'among the steps' &&
          !RegExp(r'\d (?:msk|g) ').hasMatch(sentence)) {
        continue;
      }
      test('$place: $sentence', () async {
        final recipe = await import(recipeWith(sentence));

        expect(recipe.ingredients, containsAll(_rows));
        for (final allergen in allergens) {
          expect(
            verdict(recipe, allergen),
            TriState.contains,
            reason: '$allergen in ${recipe.ingredients}',
          );
        }
      });
    }
  }

  test('each food is a row, in the order it was written', () async {
    final recipe = await import(
      _places['under the list']!(cases.keys.first),
    );

    expect(recipe.ingredients, [..._rows, '1 msk senap', 'selleri', 'grädde']);
  });

  test('a food no list knows makes the recipe unknown, not free', () async {
    for (final sentence in [
      'Jag tar alltid 1 msk senap, zhoug och grädde i min gryta.',
      'Jag tar alltid 1 msk senap, grädde och zhoug i min gryta.',
      'Jag tar alltid 1 msk senap, ras el hanout och grädde.',
      'Zhoug sist.',
      'Zhoug till servering',
      'Lite zhoug på toppen.',
    ]) {
      final recipe = await import(_places['under the list']!(sentence));
      expect(
        verdict(recipe, 'sesam'),
        TriState.unknown,
        reason: '$sentence ${recipe.ingredients}',
      );
    }
  });

  group(
    'one unknown food beside one amount is unknown, not free (BUT-2771)',
    () {
      for (final sentence in [
        'Jag tar alltid 1 msk senap och zhoug.',
        'Jag tar alltid 1 msk senap och lite zhoug i min gryta.',
        'Jag tar alltid 1 msk senap och min gröna zhoug som jag gjort själv.',
        'Jag tar alltid 1 msk senap, zhoug.',
        'Jag tar alltid 1 msk senap (och zhoug).',
        'Jag tar alltid 1 msk senap samt zhoug.',
        'Jag tar alltid 1 msk senap plus zhoug.',
        'Jag tar alltid 1 msk senap och sen zhoug.',
        'Jag tar alltid 1 msk senap och zhoug, det blir gott.',
        'Jag tar alltid 1 msk senap, zhoug, ajvarella.',
        'Jag tar alltid 1 msk senap och 1 tsk zhoug.',
        'Jag tar alltid 1 msk senap och två skedar zhoug.',
        'Jag tar alltid 1 msk senap, 1 tsk zhoug och 2 dl ris.',
        'Jag tar 1 tsk zhoug och 1 msk senap.',
        'Jag tar zhoug och 1 msk senap.',
        'Jag tar alltid 2 ägg och zhoug.',
        'Blanda 1 msk senap och zhoug i en skål.',
        'I always use 1 tbsp mustard and zhoug.',
        'Mix 1 tbsp mustard and some zhoug in a bowl.',
        'I always use 1 tbsp mustard and a spoonful of zhoug.',
        'I always use 1 tbsp mustard and two spoons of zhoug.',
        'I always use 1 tbsp mustard and a few spoonfuls of zhoug.',
        'I always use 1 tbsp mustard and some of my zhoug.',
        'I always use 1 tbsp mustard and my own green zhoug.',
        'I always use 1 tbsp mustard and also a little of my zhoug.',
        'Jag tar alltid 1 msk senap och också lite av min egen zhoug.',
        'Jag tar alltid 1 msk senap och zhoug/chermoula.',
        'Jag tar alltid 1 msk senap och zhoug/chermoula/amba.',
        'Jag tar alltid 1 msk senap och min mormors berömda gröna zhoug.',
        'I always use 1 tbsp mustard and store-bought zhoug.',
        "I always use 1 tbsp mustard and my grandmother's zhoug.",
        'I always use 1 tbsp mustard and a drizzle of zhoug.',
        'I always use 1 tbsp mustard and a generous amount of zhoug.',
        'I always use 1 tbsp mustard and a tin of the best zhoug.',
        'I always use 1 tbsp mustard and a dash zhoug.',
        'I always use 1 tbsp mustard and my zhoug mixture.',
        'Jag tar alltid 1 msk senap och en skål zhoug.',
        'Jag tar alltid 1 msk senap och min zhougröra.',
        'Jag tar alltid 1 msk senap och zhoug med en sked.',
        'Jag tar alltid 1 msk senap och zhoug på en plåt.',
        'Jag tar alltid 1 msk senap och en skål med zhoug.',
        'Jag tar alltid 1 msk senap och zhoug direkt ur burken.',
        'Jag tar alltid 1 msk senap och zhoug från burken.',
        'Jag tar alltid 1 msk senap och chermoula direkt ur burken.',
        'I always use 1 tbsp mustard and zhoug straight from the jar.',
        'I always use 1 tbsp mustard and zhoug if you like.',
        'I always use 1 tbsp mustard and that green zhoug.',
        'I always use 1 tbsp mustard and a zhoug of my own.',
        'I always use 1 cup coconut water and zhoug.',
        'I always use 1 cup pasta water and zhoug.',
        'I always use 1 cup pasta water, zhoug and cream.',
        'I always use 1 tbsp mustard and my scramble.',
        'I always use 1 tbsp rose water and zhoug.',
        'Jag tar alltid 1 msk chermoula och zhoug.',
        'Jag tar alltid 1 msk chermoula och lite ajvarella.',
        'Jag tar alltid 1 msk senap och zhougsåsen.',
      ]) {
        test(sentence, () async {
          for (final text in [
            _places['under the list']!(sentence),
            _places['over the list']!(sentence),
            'Vardagsgryta\n\n$sentence\nKoka i 20 minuter.\nServera genast.',
          ]) {
            final recipe = await import(text);
            expect(
              verdict(recipe, 'sesam'),
              TriState.unknown,
              reason: '${recipe.ingredients}',
            );
          }
        });
      }
    },
  );

  group('every unknown food in a row is a row of its own (BUT-2775)', () {
    for (final MapEntry(key: sentence, value: foods) in {
      'Jag tar alltid 1 msk senap, giardiniera och zhoug.': [
        '1 msk senap',
        'giardiniera',
        'zhoug',
      ],
      'Jag tar alltid 1 msk senap, giardiniera, ajvarella och zhoug.': [
        '1 msk senap',
        'giardiniera',
        'ajvarella',
        'zhoug',
      ],
      'Jag tar alltid 1 msk senap, giardiniera, zhoug och grädde.': [
        '1 msk senap',
        'giardiniera',
        'zhoug',
        'grädde',
      ],
      'I always use 1 tbsp mustard, giardiniera and zhoug.': [
        '1 tbsp mustard',
        'giardiniera',
        'zhoug',
      ],
      'Jag tar alltid 1 msk senap, giardiniera, rör om och servera.': [
        '1 msk senap',
        'giardiniera',
      ],
      // Before the amount too, where the recipe read as free of them.
      'Jag tar giardiniera, zhoug och 1 msk senap.': [
        'giardiniera',
        'zhoug',
        '1 msk senap',
      ],
      'Jag tar grädde, zhoug och 1 msk senap.': [
        'grädde',
        'zhoug',
        '1 msk senap',
      ],
      'Blanda zhoug och 1 msk senap.': ['zhoug', '1 msk senap'],
      'Jag tar 1 msk senap med zhoug.': ['1 msk senap', 'zhoug'],
      'Jag tar 1 msk senap och rör ner zhoug.': ['1 msk senap', 'zhoug'],
      'Jag tar 1 msk senap, tillsätt zhoug.': ['1 msk senap', 'zhoug'],
      'I use 1 tbsp mustard with zhoug.': ['1 tbsp mustard', 'zhoug'],
      'Tillsätt giardiniera, zhoug och 1 msk senap.': [
        'giardiniera',
        'zhoug',
        '1 msk senap',
      ],
      'Add zhoug and 1 tbsp mustard.': ['zhoug', '1 tbsp mustard'],
      'Zhoug och 1 msk senap.': ['zhoug', '1 msk senap'],
      'Zhoug, giardiniera och 1 msk senap.': [
        'zhoug',
        'giardiniera',
        '1 msk senap',
      ],
      'Jag tar 1 msk senap och om du vill zhoug.': ['1 msk senap', 'zhoug'],
      'Jag tar 1 msk senap, och om du vill zhoug.': ['1 msk senap', 'zhoug'],
    }.entries) {
      test(sentence, () async {
        final recipe = await import(
          'Vardagsgryta\n\n$sentence\nKoka i 20 minuter.\nServera genast.',
        );
        expect(recipe.ingredients, foods);
        expect(verdict(recipe, 'sesam'), TriState.unknown);
      });
    }
  });

  test('a food that ends as a verb does is a food', () async {
    for (final sentence in [
      'Jag tar alltid 1 msk senap och giardiniera.',
      'Jag tar alltid 1 msk senap, giardiniera och zhoug.',
    ]) {
      final recipe = await import(_places['under the list']!(sentence));
      expect(
        verdict(recipe, 'selleri'),
        TriState.unknown,
        reason: '${recipe.ingredients}',
      );
    }
  });

  group('a step, a tool or a description beside an amount is no food', () {
    for (final sentence in [
      'Smält 1 msk smör och flambera.',
      'Smält 1 msk smör och emulsionera.',
      'Smält 1 msk smör och låt svalna lite.',
      'Smält 1 msk smör och strö över.',
      'Smält 1 msk smör och bryn köttet.',
      'Smält 1 msk smör och njut!',
      'Ta fram 1 msk smör och en visp.',
      'Ta fram 1 msk smör och en stor skål.',
      'Häll i 1 dl vatten och blandningen.',
      'Ta 1 msk smör, rumsvarmt.',
      'Ta 1 msk smör, gärna osaltat.',
      'Ta 1 msk smör, typ.',
      'Ta 1 msk smör och klart!',
      'Ta 1 msk smör och allt annat.',
      'Ta 1 msk smör, knaprigt.',
      'Koka 1 msk smör tills det är gyllene och skummar.',
      'Melt 1 tbsp butter until foaming and golden.',
      'Melt 1 tbsp butter and gently fold.',
      'Melt 1 tbsp butter and whisk.',
      'Melt 1 tbsp butter and caramelize.',
      'Use 1 tbsp butter, chilled.',
      'Use 1 tbsp butter and a wooden spatula.',
      'Melt 1 tbsp butter and let simmer.',
      'Use 1 tbsp butter and a large pan.',
      'Use 1 tbsp butter, softened.',
      'Ta fram 1 msk smör, en visp och en stor skål.',
      'Ta en skål och 1 msk smör.',
      'Blanda noga och 1 msk smör.',
      'Rör om, 1 msk smör.',
      'Vispa fluffigt, 1 msk smör.',
      'Blanda de torra ingredienserna och 1 msk smör.',
      'Jag tar 1 msk smör med hög värme.',
      'Jag tar 1 msk smör med blöta händer.',
      'Jag tar 1 msk smör med lock.',
      'Jag tar 1 msk smör, om du vill.',
      'Till sist, 1 msk smör.',
      'Dagen efter, 1 msk smör.',
      'Under tiden, 1 msk smör.',
      'Jag tar 1 msk smör och använd handskar.',
      'Jag tar 1 msk smör och vispa hårt.',
      'Jag tar 1 msk smör och rör ihop.',
      'Mix the dry ingredients and 1 tbsp butter.',
    ]) {
      test(sentence, () async {
        final recipe = await import(
          'Vardagsgryta\n\n$sentence\nKoka i 20 minuter.\nServera genast.',
        );
        expect(recipe.ingredients, hasLength(1));
      });
    }
  });

  test('a step after the amount is no unknown food', () async {
    for (final sentence in [
      'Reserve 1 cup pasta water and drain the pasta.',
      'Save 1 cup pasta water and return the pasta to the pot.',
      'Save 1 cup pasta water and tip the pasta into the pan.',
      'Melt 1 tbsp butter and flip the fish.',
    ]) {
      final recipe = await import(_places['under the list']!(sentence));
      expect(
        verdict(recipe, 'sesam'),
        TriState.free,
        reason: '${recipe.ingredients}',
      );
    }
  });

  test('a recipe with no list is read from its steps', () async {
    const add = 'Tillsätt 1 msk senap, selleri och grädde.';
    for (final steps in [
      'Blanda 1 msk senap, selleri och grädde i en gryta. Koka i 20 minuter.',
      'Skala 500 g potatis och 2 morötter. $add Koka i 20 minuter.',
      'Skala 500 g potatis och 2 morötter.\n$add\nKoka i 20 minuter.',
      'Mix 1 tbsp mustard, celery and cream in a pot. Cook for 20 minutes.',
    ]) {
      final recipe = await import('Vardagsgryta\n\n$steps');
      for (final allergen in ['senap', 'selleri', 'mjölk']) {
        expect(
          verdict(recipe, allergen),
          TriState.contains,
          reason: '$allergen in ${recipe.ingredients}',
        );
      }
    }
  });

  test('foods after "Till degen -" are rows with no amount too', () async {
    for (final after in ['\n', ' ']) {
      final recipe = await import(
        'Fredagspaj\n\n$_list\n\nTill degen - vetemjöl, vatten eller lax.'
        '${after}Vi gör den på fredagar när alla är hemma.\n\n$_method',
      );
      expect(verdict(recipe, 'gluten'), TriState.contains);
      expect(verdict(recipe, 'fisk'), TriState.contains);
    }
  });

  group('adds nothing', () {
    for (final sentence in [
      'Jag tar alltid 1 msk senap, men aldrig selleri eller grädde.',
      'Jag tar alltid 1 msk senap, men aldrig selleri, grädde eller ägg.',
      'Jag tar alltid 1 msk senap utan selleri eller grädde.',
      'Jag tar alltid 1 msk senap, gärna grov, i min gryta.',
      'Jag tar alltid 1 msk senap och rör om.',
      'Jag tar alltid 1 msk senap i både biffar och sås.',
      'Jag tar alltid 1 msk senap, sedan kokar jag potatisen klar.',
      'Jag tar alltid 1 msk senap, potatis och lök i min gryta.',
    ]) {
      test(sentence, () async {
        final recipe = await import(_places['under the list']!(sentence));
        expect(recipe.ingredients.where((i) => !i.startsWith('1 msk senap')), [
          ..._rows,
        ]);
      });
    }

    for (final step in [
      'Rör ner grädden och låt sjuda.',
      'Dela degen i 4 bitar och forma 16 biffar.',
      'Spara 1 dl pastavatten.',
      'Tillsätt 2 dl grädde, 1 dl vatten och 1 tsk salt.',
      '2 ägg vispas med mjölken och en nypa salt.',
      '2 förkoka pastan.',
      'Smaklig måltid till sist.',
      'Klart till servering.',
    ]) {
      test(step, () async {
        final recipe = await import(_places['among the steps']!(step));
        expect(recipe.ingredients, _rows);
      });
    }
  });

  group('an unknown food anywhere in the sentence (BUT-2816)', () {
    for (final sentence in [
      'Zhoug om du vill och 1 msk senap.',
      'Zhoug, om du vill, och 1 msk senap.',
      'Zhoug och sedan 1 msk senap.',
      'Zhoug, rör om, och 1 msk senap.',
      'Till servering: zhoug och 1 msk senap.',
      'Jag tar 1 msk senap, om du vill ha zhoug.',
      'I use 1 tbsp mustard and if you want to, zhoug.',
      'Stek 400 g champinjoner och toppa dem gärna med zhoug.',
      'Stek 400 g champinjoner och ringla sedan över zhoug.',
      'Efter att ha stekt 500 g champinjoner rörde jag ner zhoug i kastrullen.',
      'Fry 400 g mushrooms until golden and top with zhoug.',
      'Boil 2 eggs, then dip them in zhoug.',
      'Blanda 2 dl yoghurt till våfflor med zhoug.',
      'Stek 400 g champinjoner, rör om, zhoug och servera.',
      'Smält 2 msk smör och stek pannkakor med zhoug.',
      'Stek 400 g champinjoner, servera med ris och toppa med zhoug.',
      'Stek 400 g champinjoner och servera med zhoug på toppen.',
      'Stek 400 g champinjoner och servera genast, toppad med zhoug.',
      'Stek 400 g champinjoner och servera toppad med zhoug.',
      'Stek 400 g champinjoner, servera med ris och gärna tillsätt zhoug.',
      'Stek 400 g champinjoner och servera riset och avsluta med zhoug.',
      'Stek 400 g champinjoner, servera med ris och klicka zhoug i grytan.',
      'Stek 400 g champinjoner, servera med ris och tillsätt zhoug i pannan.',
      'Stek 400 g champinjoner, servera med ris och smaksätt med zhoug.',
      'Stek 400 g champinjoner, servera med ris och vänd ner zhoug.',
      'Stek 400 g champinjoner, servera med ris och gärna toppa med zhoug.',
      'Stek 400 g champinjoner, servera med ris och pensla brödet med zhoug.',
      'Stek 400 g champinjoner, servera med ris och sallad, och sedan rör du ner zhoug.',
      'Stek 400 g champinjoner, servera med ris men rör ner zhoug i såsen.',
      'Stek 400 g champinjoner och servera med zhoug strödd över.',
      'Stek 400 g champinjoner och servera bröden fyllda med zhoug.',
      'Stek 400 g champinjoner och servera med zhoug ovanpå.',
      'Stek 400 g champinjoner och servera med zhoug i såsen.',
      'Fry 400 g mushrooms, serve with rice and fold in the zhoug.',
      'Fry 400 g mushrooms, serve with rice and spoon over zhoug.',
      'Fry 400 g mushrooms, serve with rice drizzled with zhoug.',
      'Fry 400 g mushrooms and serve with zhoug on top.',
    ]) {
      test(sentence, () async {
        final recipe = await import('Vardagsgryta\n\n$sentence\n\n$_method');
        expect(
          recipe.ingredients.map((i) => i.toLowerCase()),
          contains('zhoug'),
        );
        expect(
          AllergenVerdict.forAllergen(recipe, 'sesam').effective,
          TriState.unknown,
        );
      });
    }
  });

  group('a known food put in the dish as it is served (BUT-2816)', () {
    for (final (sentence, allergen) in [
      (
        'Stek 400 g champinjoner, servera i skålar och avsluta med grädde.',
        'mjölk',
      ),
      (
        'Stek 400 g champinjoner, servera soppan och blanda med grädde.',
        'mjölk',
      ),
      (
        'Stek 400 g champinjoner, servera med ris och använd grädde till såsen.',
        'mjölk',
      ),
      (
        'Stek 400 g champinjoner, servera med ris och tillsätt grädde i pannan.',
        'mjölk',
      ),
      (
        'Stek 400 g champinjoner, servera med sallad och klicka gräddfil i grytan.',
        'mjölk',
      ),
      (
        'Stek 400 g champinjoner och servera med sesamfrön strödda över.',
        'sesam',
      ),
      ('Stek 400 g champinjoner och servera med 1 dl grädde.', 'mjölk'),
    ]) {
      test(sentence, () async {
        final recipe = await import('Vardagsgryta\n\n$sentence\n\n$_method');
        expect(
          AllergenVerdict.forAllergen(recipe, allergen).effective,
          TriState.contains,
        );
      });
    }
  });

  // With no list of its own the recipe is read from these sentences, so
  // nothing but the rule keeps the word out of the rows.
  group('no step or word about a step is a food (BUT-2816)', () {
    for (final (sentence, word) in [
      ('Tvätta och skala 1 kilo morötter.', 'tvätta'),
      ('Stek 2 msk smör i pannan och vänd dem ibland.', 'dem'),
      ('Stek 400 g champinjoner, rör om, och håll koll.', 'koll'),
      ('Koka 400 g potatis och låt stå, kvar.', 'kvar'),
      (
        'Hetta upp 2 msk olja och lägg i kycklingen med skinnsidan nedåt.',
        'skinnsidan',
      ),
      ('If it looks too dry, add a splash of water, about 50 ml.', 'water'),
      ('Whisk 2 eggs until smooth and pale.', 'pale'),
      ('Add 2 tbsp butter and stir, really.', 'really'),
      ('Om du vill ha det krämigare, vispa ner 1 dl grädde.', 'krämigare'),
      ('Stek 400 g champinjoner och toppa inte med zhoug.', 'zhoug'),
      ('Smält 2 msk smör och stek inte pannkakor med zhoug.', 'zhoug'),
      ('Stek 400 g champinjoner och servera med zhoug.', 'zhoug'),
      ('Stek 400 g champinjoner och servera med grädde.', 'grädde'),
      ('Smält 2 msk smör och servera pannkakor med zhoug.', 'zhoug'),
      ('Fry 400 g mushrooms, then serve with zhoug and harissa.', 'harissa'),
      ('Stek 400 g champinjoner. Servera de 2 äggen med zhoug.', 'zhoug'),
      ('Fry 400 g mushrooms and serve with zhoug.', 'zhoug'),
      (
        'Stek 400 g champinjoner och servera till ris som serveras med sallad.',
        'sallad',
      ),
      ('Betyg 5, rör om, och 1 msk senap.', 'betyg'),
      ('Jag hade 2 dl grädde i såsen samt gjorde dubbelt recept.', 'dubbelt'),
      ('I used 2 dl cream in the sauce and made double.', 'double'),
      (
        'Stek 400 g champinjoner, rör om, hela vägen hem igen.',
        'vägen',
      ),
    ]) {
      test(sentence, () async {
        final recipe = await import('Vardagsgryta\n\n$sentence\n\n$_method');
        expect(
          recipe.ingredients.where((i) => i.toLowerCase().contains(word)),
          isEmpty,
        );
      });
    }
  });

  test('halva is a food also where the amount made is told', () async {
    final recipe = await import(
      'Vardagsgryta\n\nJag hade 2 dl grädde i såsen samt gjorde halva.'
      '\n\n$_method',
    );
    expect(recipe.ingredients.join(' '), contains('halva'));
  });

  test('food in the name of the recipe is no row (BUT-2742)', () async {
    final recipe = await import(
      'Gryta med 2 ägg, selleri och grädde\n\n$_list\n\n$_method',
    );
    expect(recipe.ingredients, isNot(contains('selleri')));
  });
}
