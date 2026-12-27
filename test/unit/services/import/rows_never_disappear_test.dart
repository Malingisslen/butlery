/// BUT-2699: a food the writer put on a line of its own is a row, wherever in
/// the list a heading or a blank line stands. A row that disappears here is
/// never read for allergens.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

const _methods = {
  'under a heading': 'Gör så här\nVispa allt och grädda i ugnen.',
  'without a heading':
      'Vispa allt och grädda i ugnen.\nServera kakan när den har svalnat.',
  'numbered': '1. Vispa allt och grädda i ugnen.\n2. Servera kakan kall.',
};

const _headings = [
  'Sås',
  'Deg',
  'Fyllning',
  'Topping',
  'Marinad',
  'Glasyr',
  'Övrigt',
  'Garnering',
];

List<String> _lower(List<String> rows) => [
  for (final row in rows) row.toLowerCase(),
];

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
  });
  tearDown(TestServiceLocator.reset);

  Future<RecipeCore> pasted(String text) async =>
      (await TextImportStrategy().import(text)).recipe!.core;

  ParsedRecipeStructure page(String text) =>
      SwedishLineClassifier.instance.parseStructure(text);

  /// Both readers find exactly [rows] in [text], and none of them in the
  /// steps.
  Future<void> expectRows(String text, List<String> rows) async {
    final core = await pasted(text);
    final read = page(text);
    expect(_lower(core.ingredients), _lower(rows), reason: 'pasted:\n$text');
    expect(_lower(read.ingredients), _lower(rows), reason: 'page:\n$text');
    for (final steps in [core.instructions, read.instructions]) {
      expect(_lower(steps), isNot(anyOf(_lower(rows).map(contains).toList())));
    }
    expect(core.title, 'Provrätt');
  }

  for (final word in _headings) {
    for (final heading in [word, '$word:']) {
      for (final MapEntry(key: name, value: method) in _methods.entries) {
        for (final blank in ['', '\n']) {
          final gap = blank.isEmpty ? '' : ' after a blank line';
          test('food over "$heading"$gap stays, method $name', () async {
            await expectRows(
              'Provrätt\nräkor\n$blank$heading\nhallon\n2 dl grädde\n3 ägg\n'
              '$blank$method',
              ['räkor', 'hallon', '2 dl grädde', '3 ägg'],
            );
            await expectRows(
              'Provrätt\nRäkor\nnougat\n$blank$heading\n2 dl grädde\n3 ägg\n'
              '$blank$method',
              ['Räkor', 'nougat', '2 dl grädde', '3 ägg'],
            );
          });
        }
      }
    }
  }

  test('food over two headings stays', () async {
    await expectRows(
      'Provrätt\nräkor\nSås\nhallon\nDeg:\nnougat\nsenap\n2 dl mjöl\n3 ägg\n'
      'Gör så här\nVispa allt och grädda i ugnen.',
      ['räkor', 'hallon', 'nougat', 'senap', '2 dl mjöl', '3 ägg'],
    );
  });

  for (final intro in ['', 'Ingredienser\n']) {
    for (final MapEntry(key: name, value: method) in _methods.entries) {
      for (final below in ['\n', '\n\n']) {
        final header = intro.isEmpty ? 'no list heading' : 'a list heading';
        final gap = below.length == 1 ? 'right below' : 'a blank line below';
        test('rows on both sides of a blank line stay: '
            '$header, method $name $gap', () async {
          await expectRows(
            'Provrätt\n${intro}Räkor\nnougat\n\nhallon\n2 dl grädde$below'
            '$method',
            ['Räkor', 'nougat', 'hallon', '2 dl grädde'],
          );
          await expectRows(
            'Provrätt\n${intro}2 dl grädde\n3 ägg\n\nRäkor\nhallon$below'
            '$method',
            ['2 dl grädde', '3 ägg', 'Räkor', 'hallon'],
          );
          await expectRows(
            'Provrätt\n${intro}2 dl grädde\nräkor\n\n3 ägg\nsalt$below'
            '$method',
            ['2 dl grädde', 'räkor', '3 ägg', 'salt'],
          );
        });
      }
    }
  }

  test('food under "Steg 1" in the list stays', () async {
    for (final gap in ['\n', '\n\n']) {
      final text = [
        'Provrätt',
        'Ingredienser',
        '2 dl mjöl',
        'räkor',
        'Steg 1',
        'hallon',
        '3 ägg',
        'Gör så här',
        'Vispa allt och grädda i ugnen.',
      ].join(gap);
      for (final rows in [
        (await pasted(text)).ingredients,
        page(text).ingredients,
      ]) {
        expect(rows, containsAll(['2 dl mjöl', 'räkor', 'hallon', '3 ägg']));
      }
    }
  });

  for (final row in [
    '1 Tbsp red wine vinegar',
    'Freshly ground black pepper, to taste',
    'Bread for dunking',
    'Croutons (Note 4)',
    'Cream or extra virgin olive oil, for drizzling',
    'parmaskinka eller annat gott kallskuret som t.ex salami eller breasola',
  ]) {
    test('"$row" with no heading over the list is a row', () async {
      final read = await pasted(
        'Kvällsmat\n\n1 tbsp butter\n$row\n1 cup cream\n\n'
        'Vispa allt och grädda i ugnen.',
      );
      expect(read.ingredients, hasLength(3));
      expect(
        read.ingredients[1].toLowerCase(),
        startsWith(
          row
              .toLowerCase()
              .split(' ')
              .take(2)
              .join(' ')
              .replaceFirst(' (note', ''),
        ),
      );
    });
  }

  test('a first row that counts food is a row and no title or yield', () async {
    for (final next in [
      '4 dl grädde',
      '500 g färsk lång pasta, gärna fransk',
    ]) {
      final read = await pasted(
        'Kvällsmat\n\n4 portionsbitar lax\n$next\nsalt\n\n'
        'Vispa allt och grädda i ugnen.',
      );
      expect(read.ingredients.first, '4 portionsbitar lax');
    }
  });

  test('an English step broken over two lines is no row', () async {
    final read = await pasted(
      'Kvällsmat\n\n1 tbsp butter\n\n1 cup cream\n\n1 egg yolk\n\n'
      'Boil the potatoes in lightly salted water for about\n'
      '20 minutes. Pour off the water and mash the potatoes.\n',
    );
    expect(read.ingredients, ['1 tbsp butter', '1 cup cream', '1 egg yolk']);
    expect(read.instructions.first, startsWith('Boil the potatoes'));
  });

  test('a last row that only its remark tells is kept', () async {
    for (final row in ['Croutons (Note 4)', 'Sumac, to taste']) {
      final read = await pasted(
        'Kvällsmat\n\n1 tbsp butter\n1 cup cream\n$row\n\n'
        'Vispa allt och grädda i ugnen.',
      );
      expect(read.ingredients, hasLength(3), reason: row);
    }
  });

  test('a step under the rows is no row, broken or not', () async {
    const rows = '1 tbsp butter\n2 chicken breasts\n1 cup cream\n\n';
    const steps = {
      'Season the chicken all over with salt and leave it in the fridge for\n'
          'at least an hour. Roast until golden.': [
        'Season the chicken',
        'an hour',
      ],
      'Under tiden kokar du riset enligt anvisningen på\n'
          'förpackningen. Häll av vattnet.': [
        'Under tiden',
        'Häll av vattnet',
      ],
      'This is where the chicken goes with its marinade into\n'
          'your deepest bowl. Leave it overnight.': [
        'This is where',
      ],
      '1) Add the cream to the pan and\nstir it through.': <String>[],
      '1) Add the cream to the pan with some butter\n'
              '2) Fry the chicken in the butter until golden':
          <String>[],
      'Allt det marinerade från kvällen innan ned i grytan med smör, olja, '
          'vitlök, citron, lite grädde och resten av den svarta pepparn\n'
          'In i ugnen med alltihop': [
        'kvällen innan',
      ],
      'Season the chicken with salt and pepper\n'
          'Roast in the oven until golden': [
        'Season the chicken',
      ],
    };
    for (final MapEntry(:key, :value) in steps.entries) {
      final read = await pasted('Kvällsmat\n\n$rows$key');
      expect(read.ingredients, [
        '1 tbsp butter',
        '2 chicken breasts',
        '1 cup cream',
      ], reason: key);
      for (final part in value) {
        expect(
          read.instructions.join(' ').toLowerCase(),
          contains(part.toLowerCase()),
        );
      }
    }
  });

  test('the fillings under a list in one paragraph are rows', () async {
    const text =
        'Semlor\n\n100 g smör, 3 dl mjölk, 50 g jäst, ½ tsk salt, 1 dl socker, '
        '1 ägg, knappt 1 liter vetemjöl, 1 ägg till pensling,\n\n'
        'Fyllning 1: 150 g mandelmassa\n\n'
        'Fyllning 2: 125 g sötmandel, inkråm, 1 dl socker\n\n'
        'Garnering: 2 dl vispgrädde, florsocker\n\n'
        'Gör så här:\n\nVispa allt och grädda i ugnen.';
    for (final rows in [
      (await pasted(text)).ingredients,
      page(text).ingredients,
    ]) {
      final all = rows.join('\n').toLowerCase();
      for (final food in ['smör', 'mandelmassa', 'sötmandel', 'vispgrädde']) {
        expect(all, contains(food));
      }
    }
  });

  test('foods with commas under a part below the method are rows', () async {
    for (final (list, method) in [
      ('', ''),
      ('Ingredienser\n\n', 'Gör så här\n\n'),
    ]) {
      final text =
          'Semlor\n\n${list}100 g smör\n\n3 dl mjölk\n\n$method'
          'Smula ner jästen i en bunke. Grädda bullarna i 250 grader.\n\n'
          'Fyllning till semlorna\n\n'
          'Mandelmassa, vispgrädde, brödet från semlorna\n\n'
          'Skär av locken på semlorna, och vispa grädden.';
      for (final rows in [
        (await pasted(text)).ingredients,
        page(text).ingredients,
      ]) {
        expect(
          _lower(rows),
          contains('mandelmassa, vispgrädde, brödet från semlorna'),
          reason: text,
        );
      }
    }
  });

  test('a step among the steps that names food is no row', () async {
    for (final step in [
      'Bröd, ost och sallad serveras till soppan',
      'Under tiden kokar du potatis och ägg',
      '2 ägg vispas med mjölken och en nypa salt',
      'Smör, mjölk och ost blandas i en kastrull',
      'Potatisen ska vara helt mjuk innan grädden hälls i',
    ]) {
      final core = await pasted(
        'Kvällsmat\n\nIngredienser\n1 msk smör\n2 dl grädde\n\nGör så här\n'
        'Vispa allt och grädda i ugnen.\n$step\nServera direkt.',
      );
      expect(core.ingredients, ['1 msk smör', '2 dl grädde']);
      expect(core.instructions.join(), contains(step));
    }
  });

  test('a step beside the list of a variant is no row', () async {
    for (final (step, below) in [
      ('Potatisen ska vara helt mjuk innan du fortsätter', '1 päron'),
      ('2 ägg ska vispas med mjölken i en stor bunke', 'Valnötter och päron'),
    ]) {
      final core = await pasted(
        'Kvällsmat\nIngredienser\n1 msk smör\n2 dl grädde\nGör så här\n'
        'Vispa allt och grädda i ugnen\n$step\n$below\nServera direkt.',
      );
      expect(_lower(core.ingredients), isNot(contains(step.toLowerCase())));
      expect(core.instructions.join(), contains(step));
    }
  });

  test('a time alone on its line under the rows is no row', () async {
    final read = await pasted(
      'Kvällsmat\n\n1 tbsp butter\n1 cup cream\n20 minutes\n\n'
      'Vispa allt och grädda i ugnen.',
    );
    expect(read.ingredients, ['1 tbsp butter', '1 cup cream']);
    final prep = await pasted(
      'Kvällsmat\n\n1 tbsp butter\n1 cup cream\n30 minutes prep time\n\n'
      'Vispa allt och grädda i ugnen.',
    );
    expect(prep.ingredients, ['1 tbsp butter', '1 cup cream']);
  });

  test('the list of a variant below the method keeps its bare foods', () async {
    for (final gap in ['\n', '\n\n']) {
      final text = [
        'Pizza',
        'Ingredienser',
        '5 dl mjöl',
        'Gör så här',
        'Arbeta degen i tio minuter.',
        'Grädda pizzan i ugnen.',
        '1 päron, gärna conference',
        'grovt hackade valnötter',
        'flytande honung',
        'Skiva päron och lägg på pizzan.',
      ].join(gap);
      final core = await pasted(text);
      for (final rows in [page(text).ingredients, core.ingredients]) {
        expect(rows, contains('grovt hackade valnötter'), reason: gap);
        expect(rows, contains('flytande honung'), reason: gap);
      }
      expect(core.instructions.last, startsWith('Skiva päron'));
    }
  });

  test('a yield beside such a list is no row', () async {
    const text =
        'Pizza\nIngredienser\n5 dl mjöl\nGör så här\n'
        'Arbeta degen i tio minuter.\nLasagne, 4 portioner\n1 päron\nvalnötter\n'
        'Skiva päron och lägg på pizzan.';
    for (final rows in [
      page(text).ingredients,
      (await pasted(text)).ingredients,
    ]) {
      expect(rows, contains('valnötter'));
    }
    expect(page(text).ingredients, isNot(contains('Lasagne, 4 portioner')));
  });

  test('"Övrigt:" groups the rows below it and is no row', () async {
    await expectRows(
      'Provrätt\nIngredienser\n2 dl grädde\nÖvrigt:\nräkor\nGör så här\n'
      'Vispa allt och grädda i ugnen.',
      ['2 dl grädde', 'räkor'],
    );
  });

  test('a title that names food is no row, with a heading below it', () async {
    for (final heading in ['Sås', 'Sås:', 'Deg', 'Topping:']) {
      final text =
          'Räksallad med dill\n$heading\n2 dl grädde\n3 ägg\n'
          'Gör så här\nVispa allt och grädda i ugnen.';
      expect((await pasted(text)).ingredients, ['2 dl grädde', '3 ägg']);
      expect(page(text).ingredients, ['2 dl grädde', '3 ägg']);
    }
  });

  test('a page\'s menu over a heading is no row', () async {
    const text =
        'Provrätt\nMeny\nLogga in\nSås\n2 dl grädde\n'
        '3 ägg\nGör så här\nVispa allt och grädda i ugnen.';
    expect((await pasted(text)).ingredients, ['2 dl grädde', '3 ägg']);
    expect(page(text).ingredients, ['2 dl grädde', '3 ägg']);
  });

  for (final row in [
    'räkor (skalade)',
    '1-2 räkor',
    'Crème fraîche',
    'Lite räkor',
    'mjölk så det räcker',
    'ev. räkor',
    'Räkor att toppa med',
    'Hackade nötter',
  ]) {
    test('"$row" is a row in a list without a heading', () async {
      final food = row.replaceAll(
        RegExp(r' ?\(.*|^1-2 |^Lite |^ev\. | så det.*| att .*|^Hackade '),
        '',
      );
      for (final text in [
        'Provrätt\n$row\n2 dl vatten\n1 tsk salt\nGör så här\nRör om.',
        'Provrätt\n2 dl vatten\n$row\n1 tsk salt\nGör så här\nRör om.',
        'Provrätt\n2 dl vatten\n1 tsk salt\n$row\nGör så här\nRör om.',
      ]) {
        for (final rows in [
          (await pasted(text)).ingredients,
          page(text).ingredients,
        ]) {
          expect(rows, hasLength(3), reason: text);
          expect(
            rows.join('\n').toLowerCase(),
            contains(food.toLowerCase()),
            reason: text,
          );
        }
      }
    });
  }

  group('foods inside a pasted row', () {
    Future<String> rows(String row) async => (await pasted(
      'Provrätt\nIngredienser\n2 dl vatten\n$row\n1 tsk salt\n'
      'Gör så här\nRör om.',
    )).ingredients.join('\n').toLowerCase();

    test('in a parenthesis stay', () async {
      expect(
        await rows('1 pkt kryddmix (senap, selleri)'),
        stringContainsInOrder(['kryddmix', 'senap', 'selleri']),
      );
      expect(
        await rows('Dressing (majonnäs, senap)'),
        stringContainsInOrder(['majonnäs', 'senap']),
      );
    });

    test(
      'in a parenthesis stay with the fat content that names the kind, '
      'since margarine is read as free of milk and light margarine is not',
      () async {
        expect(await rows('50 g margarin (40 %)'), contains('40 %'));
      },
    );

    for (final (text, foods) in [
      (
        'Provrätt\n1 förpackning kryddmix (senap, selleri, vetemjöl, mjölk)\n'
            '2 dl vatten\n1 tsk salt\nGör så här\nRör om.',
        ['kryddmix', 'vetemjöl', 'vatten'],
      ),
      (
        'Provrätt\nbuljongtärning (grönsak eller kyckling efter smak)\nmandel',
        ['buljongtärning', 'mandel'],
      ),
      (
        'Provrätt\n1 paket fetaost\n2 dl grädde\n'
            'Zhoug (koriander, chili, vitlök, spiskummin, olivolja, citron)\n'
            '3 ägg\nTillagning\nBlanda allt i en skål.',
        ['zhoug', 'olivolja'],
      ),
    ]) {
      test('do not make the row too long to be one, with no heading: '
          '${foods.first}', () async {
        final rows = (await pasted(text)).ingredients.join('\n').toLowerCase();
        for (final food in foods) {
          expect(rows, contains(food));
        }
      });
    }

    test('after what another food is for stay', () async {
      expect(
        await rows('1 ägg till pensling + sesamfrön'),
        stringContainsInOrder(['ägg', 'sesamfrön']),
      );
    });

    test('as a choice after what another food is for stay', () async {
      expect(
        await rows('smör till stekning eller jordnötsolja'),
        contains('jordnötsolja'),
      );
      expect(
        await rows('ströbröd till formen / mandel'),
        contains('mandel'),
      );
      expect(
        await rows('1 dl olja till stekning eller fritering'),
        isNot(contains('fritering')),
      );
    });

    test('after "till exempel" and after two purposes stay', () async {
      expect(
        await rows('2 dl nötter, till exempel hasselnötter'),
        contains('hasselnötter'),
      );
      expect(
        await rows('1 dl nötter till exempel hasselnötter eller mandel'),
        stringContainsInOrder(['hasselnötter', 'mandel']),
      );
      expect(
        await rows('1 dl grädde till såsen, smör till stekning samt räkor'),
        stringContainsInOrder(['grädde', 'smör', 'räkor']),
      );
    });

    test('of a row longer than a hundred characters stay', () async {
      expect(
        await rows(
          '2 dl blandade nötter, till exempel hasselnötter, valnötter, '
          'mandlar, pekannötter och cashewnötter, som du grovhackar själv',
        ),
        stringContainsInOrder(['hasselnötter', 'cashewnötter']),
      );
    });
  });

  const nuts =
      'nötter som hasselnötter, valnötter, mandlar, pekannötter, '
      'cashewnötter och paranötter som du grovhackar själv';
  for (final heading in ['Ingredienser\n', '']) {
    final under = heading.isEmpty ? 'no heading' : 'the list heading';
    for (final (row, last) in [
      ('blandade $nuts', 'paranötter'),
      ('Blandade $nuts.', 'paranötter'),
      ('2 dl blandade $nuts.', 'paranötter'),
      ('blandade nötter som hasselnötter och valnötter', 'valnötter'),
      (
        'Färska räkor med skal från en bra fiskhandlare, gärna sådana som är '
            'kokta samma dag och inte frysta i förväg, ungefär ett kilo',
        'räkor',
      ),
    ]) {
      test('the wordy row "${row.substring(0, 24)}…" (${row.length}) stays '
          'whole under $under', () async {
        final text =
            'Provrätt\n${heading}2 dl vatten\n$row\n1 tsk salt\n'
            'Gör så här\nRör om.';
        for (final rows in [
          (await pasted(text)).ingredients,
          page(text).ingredients,
        ]) {
          expect(rows, hasLength(3), reason: text);
          expect(rows[1].toLowerCase(), contains(last));
        }
      });
    }
  }

  test('a wordy row over a list with no heading, or between blank lines, '
      'stays', () async {
    const row = 'blandade nötter som hasselnötter och paranötter du hackar';
    for (final text in [
      'Provrätt\n$row\n2 dl vatten\n1 tsk salt\nGör så här\nRör om.',
      'Provrätt\n\n2 dl vatten\n\n$row\n\n1 tsk salt\n\nGör så här\nRör om.',
    ]) {
      expect((await pasted(text)).ingredients, contains(row), reason: text);
      expect(page(text).ingredients, contains(row), reason: text);
    }
  });

  test('a pasted greeting that opens on food is no row', () async {
    const text =
        'Provrätt\nRäkor, grädde och dill, vad gott!\n2 dl vatten\n'
        '1 tsk salt\nGör så här\nRör om.';
    expect((await pasted(text)).ingredients, ['2 dl vatten', '1 tsk salt']);
  });

  for (final (text, foods) in [
    (
      'Provrätt\n1 tsk salt\nsenap\nZhoug\n3 ägg\nGör så här\nRör om.',
      ['senap', 'zhoug', 'ägg'],
    ),
    (
      'Provrätt\n1 tsk salt\nsmör till formen\nGarnering\n\nnougat\n'
          '2 dl grädde\nVispa allt och grädda i ugnen.\nGör så här\nRör om.',
      ['smör', 'nougat', 'grädde'],
    ),
    (
      'Provrätt\n2 dl grädde\nGarnering\nSteg 1\nsmör till formen\n\n'
          'Mjölk:\n',
      ['smör', 'mjölk'],
    ),
    (
      'Provrätt\n2 dl yoghurt\nSteg 1\nDressing (majonnäs, senap)\n\n'
          '2 nötkluster\n\nGör så här\nRör om.',
      ['majonnäs', 'nötkluster'],
    ),
    (
      'Provrätt\n3 ägg\nGör så här\nRör om.\nTill servering:\n2 dl grädde\n'
          'Vetemjöl, 3 dl',
      ['grädde', 'vetemjöl'],
    ),
    (
      'Provrätt\nen nypa saffran\n2 msk olivolja\n\nPumpernickel\n'
          'Ströbröd till formen\n\nTillagning\nKoka upp vatten.',
      ['saffran', 'ströbröd'],
    ),
    (
      '3 ägg\n1 pumpernickel\nKesella\nTillagning\nKoka upp vatten.',
      ['pumpernickel', 'kesella'],
    ),
    (
      'Provrätt\n1,5 dl vatten\nbuljongtärning (grönsak eller kyckling efter '
          'smak)\n3 ägg\nTillagning\nKoka upp vatten.',
      ['buljongtärning'],
    ),
    (
      'Provrätt\n½ dl mjölk\nFoto: Anna Berg\n'
          'margarin (minst 80 % fett, eller smör om du hellre vill det)\n\n'
          'sesamfrön\n1. Blanda allt i en skål.',
      ['mjölk', 'margarin', 'sesamfrön'],
    ),
    (
      '4 skivor bacon\nMajonnäs\n\nTillagning\nKoka upp vatten.',
      ['bacon', 'majonnäs'],
    ),
    (
      'senap\n1-2 räkor\n½ dl mjölk\nTillagning\nKoka upp vatten.',
      ['senap', 'räkor'],
    ),
  ]) {
    test('food stays, whichever row is measured first: '
        '${foods.join(', ')}', () async {
      final rows = (await pasted(text)).ingredients.join('\n').toLowerCase();
      for (final food in foods) {
        expect(rows, contains(food));
      }
    });
  }

  test('a row that opens on the letters of a verb stays a row, '
      'right over the method heading', () async {
    final core = await pasted(
      'Provrätt\n2 dl grädde\n3 ägg\nStröbröd till formen och till paneringen'
      '\n\nTillagning\nBlanda allt i en skål.',
    );
    expect(
      core.ingredients.join('\n').toLowerCase(),
      contains('ströbröd'),
    );
    expect(core.instructions.join('\n').toLowerCase(), isNot(contains('strö')));
  });

  test('a step with no heading over it stays a step', () async {
    const steps = [
      'Smöret smälts i en kastrull, sedan hälls mjölken i.',
      'Ägg och socker vispas tills det blir pösigt.',
    ];
    final core = await pasted(
      'Provrätt\nIngredienser\n2 dl grädde\n3 ägg\n100 g smör\n'
      '${steps.join('\n')}',
    );
    expect(core.ingredients, ['2 dl grädde', '3 ägg', '100 g smör']);
    expect(core.instructions, steps);
  });

  test('what a page says of the recipe is no row', () async {
    for (final label in [
      'Glutenfri',
      'Laktosfri',
      'Dessert',
      'Vegetariskt, glutenfritt',
    ]) {
      final text =
          'Provrätt\nräkor\n$label\nhallon\n2 dl grädde\n$label\n3 ägg\n'
          'Gör så här\nRör om.';
      const rows = ['räkor', 'hallon', '2 dl grädde', '3 ägg'];
      expect((await pasted(text)).ingredients, rows, reason: label);
      expect(page(text).ingredients, rows, reason: label);
    }
    const food =
        'Provrätt\nGlutenfri pasta\n2 dl grädde\nLaktosfri mjölk\n3 ägg';
    expect(page(food).ingredients, hasLength(4));
    expect((await pasted(food)).ingredients, hasLength(4));
  });

  test('a decoration line or "Till såsen" between rows ends no list', () async {
    for (final line in ['***', 'Till såsen']) {
      final core = await pasted(
        'Provrätt\nräkor\n$line\nhallon\n2 dl grädde\n1 tsk salt\n'
        'Gör så här\nRör om.',
      );
      expect(core.ingredients, [
        'räkor',
        'hallon',
        '2 dl grädde',
        '1 tsk salt',
      ]);
    }
  });

  test('food over a single measured row that is a spice stays', () async {
    final core = await pasted(
      'Provrätt\nräkor\n1 tsk salt\nGör så här\nRör om.',
    );
    expect(core.ingredients, ['räkor', '1 tsk salt']);
  });

  test('page words and talk near a list are no rows', () async {
    for (final line in ['Facebook', 'Passar till fisk']) {
      final core = await pasted(
        'Provrätt\n2 dl grädde\n3 ägg\n$line\n'
        'Gör så här\nRör om.',
      );
      expect(core.ingredients, ['2 dl grädde', '3 ägg'], reason: line);
    }
  });
}
