/// BUT-2636: short rows a pasted recipe must keep, so that their allergens are
/// read: names of two letters, rows that say what they are for ("Smör till
/// degen"), rows without an amount below the method or above the first
/// measured row. The rows that must stay OUT are here too.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/text_import_strategy.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

const _steps = [
  'Blanda allt i en stor bunke och låt stå en stund.',
  'Grädda i ugnen i 20 minuter tills ytan har fått färg.',
];

void main() {
  late TextImportStrategy strategy;

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    strategy = TextImportStrategy();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<Recipe> parse(List<String> lines) async {
    final result = await strategy.import(lines.join('\n'));
    expect(result.isSuccess, isTrue, reason: result.errorMessage);
    return result.recipe!;
  }

  List<String> rowsOf(Recipe r) => [
    for (final row in r.ingredients) row.toLowerCase(),
  ];

  /// [row] in the middle of the ingredient list.
  Future<List<String>> inList(String row, {required bool header}) async =>
      rowsOf(
        await parse([
          'Provrätt',
          '',
          if (header) 'Ingredienser',
          '2 dl grädde',
          row,
          '1 dl mjölk',
          '',
          'Gör så här',
          ..._steps,
        ]),
      );

  Future<Recipe> belowMethod(List<String> rows) => parse([
    'Provrätt',
    '',
    'Ingredienser',
    '2 dl grädde',
    '1 dl mjölk',
    '',
    'Gör så här',
    ..._steps,
    ...rows,
  ]);

  group('a name of two letters', () {
    for (final header in [true, false]) {
      for (final row in ['Öl', 'Ål', 'Te', 'Is', '- Öl', '(Ål)']) {
        test('"$row" stays, header: $header', () async {
          final name = row.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
          expect(await inList(row, header: header), [
            '2 dl grädde',
            name.toLowerCase(),
            '1 dl mjölk',
          ]);
        });
      }
    }

    test('two letters that name nothing to eat stay out', () async {
      for (final row in ['na', 'n.a.', 'ml', 'OK', 'av', 'ur', 'x', '...']) {
        expect(
          await inList(row, header: true),
          ['2 dl grädde', '1 dl mjölk'],
          reason: row,
        );
      }
    });
  });

  group('"Naan" is a bread, not a leftover "na"', () {
    for (final header in [true, false]) {
      test('header: $header', () async {
        expect(await inList('Naan', header: header), contains('naan'));
      });
    }
  });

  group('a row that says what it is for', () {
    for (final (row, food) in [
      ('Smör till degen', 'smör'),
      ('- Smör till degen', 'smör'),
      ('Ägg till smeten', 'ägg'),
      ('2 ägg till degen', '2 ägg'),
      ('Mjöl till utbakning av degen', 'mjöl'),
      ('Nougat till smeten', 'nougat'),
      ('Smör till pensling efter gräddning', 'smör'),
    ]) {
      test('"$row" stays', () async {
        expect(
          await inList(row, header: true),
          contains(startsWith(food)),
        );
      });
    }

    test('a sentence about the dough is not a row', () async {
      expect(
        await inList('Resten ska i smeten', header: true),
        ['2 dl grädde', '1 dl mjölk'],
      );
    });

    test('work on the dough is not a row', () async {
      for (final row in [
        'Häll i smeten',
        'Rulla ut degen',
        'Smeten ska vara slät',
        'Resten av smeten',
      ]) {
        expect(
          await inList(row, header: true),
          ['2 dl grädde', '1 dl mjölk'],
          reason: row,
        );
      }
    });
  });

  group('a row below the method', () {
    for (final (row, kept) in [
      ('Hasselnötter', 'hasselnötter'),
      ('Räkor', 'räkor'),
      ('Öl', 'öl'),
      ('Naan', 'naan'),
      ('Hasselnötter till servering', 'hasselnötter'),
      ('3 ägg', '3 ägg'),
      ('2 nötkluster', '2 nötkluster'),
      // No word list knows these.
      ('Is', 'is'),
      ('2 pumpernickel', '2 pumpernickel'),
      // BUT-2242: a row that lost its amount.
      ('Ägg:', 'ägg'),
    ]) {
      for (final blank in [true, false]) {
        test('"$row" is an ingredient, blank line: $blank', () async {
          final recipe = await belowMethod([if (blank) '', row]);

          expect(rowsOf(recipe), [
            '2 dl grädde',
            '1 dl mjölk',
            startsWith(kept),
          ]);
          expect(recipe.instructions, _steps);
        });
      }
    }

    for (final blank in [true, false]) {
      test('"Salta mandlar" is a row, blank line over it: $blank', () async {
        final recipe = await belowMethod([if (blank) '', 'Salta mandlar']);

        expect(rowsOf(recipe), contains('salta mandlar'));
      });

      test('"Salta fisken" is a step, blank line over it: $blank', () async {
        final recipe = await belowMethod([if (blank) '', 'Salta fisken']);

        expect(rowsOf(recipe), ['2 dl grädde', '1 dl mjölk']);
        expect(recipe.instructions, contains('Salta fisken.'));
      });
    }

    test('salted nuts stay with and without the ingredient header', () async {
      const rows = ['Salta jordnötter', 'Salta mandlar eller cashewnötter'];
      for (final header in [true, false]) {
        final recipe = await parse([
          'Provrätt',
          '',
          if (header) 'Ingredienser',
          ...rows,
          '2 dl grädde',
          '1 dl mjölk',
          '',
          'Gör så här',
          ..._steps,
        ]);

        expect(
          rowsOf(recipe),
          [
            'salta jordnötter',
            startsWith('salta mandlar'),
            '2 dl grädde',
            '1 dl mjölk',
          ],
          reason: 'header: $header',
        );
      }
    });

    for (final (name, lines, rows) in [
      (
        'a step with no full stop and a blank line',
        ['Servera direkt ur formen', '', 'Räkor'],
        ['räkor'],
      ),
      (
        'a step ending in an exclamation mark',
        ['Servera genast ur formen!', 'Räkor'],
        ['räkor'],
      ),
      (
        'a measured row under an unfinished step',
        ['Servera direkt ur formen', '2 dl yoghurt', 'Räkor'],
        ['2 dl yoghurt', 'räkor'],
      ),
      (
        'a step, the next row in lower case',
        ['Räkor', 'hasselnötter'],
        ['räkor', 'hasselnötter'],
      ),
      (
        'a step, lower-case text a blank line down',
        ['Räkor', '', 'smaklig måltid'],
        ['räkor'],
      ),
      ('a step, counted and capitalised', ['2 Räkor'], ['2 räkor']),
    ]) {
      test('a row right below $name is kept', () async {
        expect(rowsOf(await belowMethod(lines)), [
          '2 dl grädde',
          '1 dl mjölk',
          ...rows,
        ]);
      });
    }

    test('several rows in a run all stay', () async {
      final recipe = await belowMethod(['', 'Hasselnötter', 'Räkor', '3 ägg']);

      expect(
        rowsOf(recipe),
        ['2 dl grädde', '1 dl mjölk', 'hasselnötter', 'räkor', '3 ägg'],
      );
      expect(recipe.instructions, _steps);
    });

    for (final heading in ['Topping:', 'Topping', 'Till servering:']) {
      test('"$heading" over a measured row opens the list again', () async {
        final recipe = await belowMethod([
          '',
          heading,
          '2 dl yoghurt',
          '3 ägg',
          'Hasselnötter',
          'Nougat',
          'Häll yoghurten över kakan och strö över nötterna.',
        ]);

        expect(rowsOf(recipe), [
          '2 dl grädde',
          '1 dl mjölk',
          '2 dl yoghurt',
          '3 ägg',
          'hasselnötter',
          'nougat',
        ]);
        expect(recipe.instructions, [
          ..._steps,
          'Häll yoghurten över kakan och strö över nötterna.',
        ]);
        // BUT-2242: on this path only a heading with a colon groups its rows.
        final group = heading.endsWith(':')
            ? heading.substring(0, heading.length - 1)
            : null;
        expect(
          [for (final i in recipe.structuredIngredients) i.section],
          [null, null, group, group, group, group],
        );
      });
    }

    group('a list opened again below the method', () {
      Future<Recipe> part(List<String> lines) =>
          belowMethod(['', 'Topping:', '2 dl yoghurt', ...lines]);

      for (final lines in [
        ['Toppa kakan'],
        ['Servera direkt'],
        ['Smaklig måltid'],
        ['Njut!'],
        ['Njut av den'],
        ['Lycka till med baket'],
        ['Klart att servera.'],
        ['Toppa kakan', 'Servera direkt', 'Smaklig måltid'],
        ['', 'Dags för fika'],
        ['Strö sedan över', 'hasselnötter', 'och servera genast.'],
        ['Skalla, skala och mal mandeln.'],
        ['Toppa kakan', 'Skalla, skala och mal mandeln.'],
        ['Toppa kakan', 'Skalla mandeln.'],
        ['Salta fisken'],
        ['Salta och peppra'],
        ['Salta jordnötter.'],
      ]) {
        test('$lines is not a row', () async {
          expect(
            rowsOf(await part(lines)),
            ['2 dl grädde', '1 dl mjölk', '2 dl yoghurt'],
          );
        });
      }

      for (final (lines, rows) in [
        (['Nougat'], ['nougat']),
        (['Nougat', 'Toppa kakan'], ['nougat']),
        (['Rostade hasselnötter.'], ['rostade hasselnötter']),
        (['Riven choklad'], ['riven choklad']),
        (['', 'Nougat', '', 'Riven ost'], ['nougat', 'riven ost']),
        (['Toppa kakan', 'Räkor'], ['räkor']),
        (['Toppa kakan', 'Riven ost'], ['riven ost']),
        (['Smaklig måltid', '', 'Räkor'], ['räkor']),
        (['Toppa kakan', 'Servera direkt', '3 ägg'], ['3 ägg']),
        (['Salta jordnötter'], ['salta jordnötter']),
        (['Salta mandlar', 'Räkor'], ['salta mandlar', 'räkor']),
        (['Salta jordnötter och mandlar'], ['salta jordnötter och mandlar']),
        (['Toppa kakan', 'Salta cashewnötter'], ['salta cashewnötter']),
      ]) {
        test('$lines keeps $rows', () async {
          expect(rowsOf(await part(lines)), [
            '2 dl grädde',
            '1 dl mjölk',
            '2 dl yoghurt',
            for (final row in rows) startsWith(row),
          ]);
        });
      }

      test('its steps join the method', () async {
        final recipe = await part(['Toppa kakan', 'Servera direkt']);

        expect(
          recipe.instructions,
          [..._steps, 'Toppa kakan.', 'Servera direkt.'],
        );
      });
    });

    test('a heading for the rows ends the reopened list', () async {
      final recipe = await belowMethod([
        '',
        'Topping:',
        '2 dl yoghurt',
        'Detta behövs:',
        '',
        'Dumlekola',
      ]);

      expect(rowsOf(recipe), contains('dumlekola'));
    });

    for (final heading in ['Gör så här', 'Så gör du:', 'Tillagning']) {
      test('"$heading" ends the part below the method', () async {
        final recipe = await belowMethod([
          '',
          'Topping:',
          '2 dl yoghurt',
          heading,
          'Vispa yoghurten med',
          'Riven choklad i en bunke',
        ]);

        expect(rowsOf(recipe), ['2 dl grädde', '1 dl mjölk', '2 dl yoghurt']);
        expect(recipe.instructions, contains('Riven choklad i en bunke.'));
      });
    }

    test('an amount and a stray letter is not a row', () async {
      for (final line in ['1 r', '1 t', '2 n', '1 h', '5 v']) {
        expect(
          rowsOf(await belowMethod(['', line])),
          ['2 dl grädde', '1 dl mjölk'],
          reason: line,
        );
      }
      expect(rowsOf(await belowMethod(['', '2 öl'])), contains('2 öl'));
    });

    test('"Mjölk:" stays a row and never becomes a heading', () async {
      final recipe = await parse([
        'Provrätt',
        '',
        'Ingredienser',
        '2 dl grädde',
        '',
        'Gör så här',
        ..._steps,
        '',
        'Mjölk:',
        '2 dl yoghurt',
      ]);

      expect(rowsOf(recipe), ['2 dl grädde', 'mjölk', '2 dl yoghurt']);
      expect(
        [for (final i in recipe.structuredIngredients) i.section],
        [null, null, null],
      );
    });

    test('"Räkor:" over a measured row is its heading, not a row', () async {
      final recipe = await belowMethod(['', 'Räkor:', '1 citron', '2 dl dill']);

      expect(
        rowsOf(recipe),
        ['2 dl grädde', '1 dl mjölk', '1 citron', '2 dl dill'],
      );
    });

    test('what is a step or a greeting is not a row', () async {
      for (final line in [
        'Servera med ris',
        // "Lägg" and "stek" are cuts of meat too.
        'Lägg till sist i lite salt',
        'Stek till servering',
        'Smaklig måltid',
        'Lycka till!',
        '2 Stek fisken',
        '3 Klart',
        'Strö över hasselnötter',
        '#räkor',
        '87 kommentarer',
        '12 röster',
        '4 personer',
        '21 december 2026',
        '2 dagar sedan',
      ]) {
        expect(
          rowsOf(await belowMethod(['', line])),
          ['2 dl grädde', '1 dl mjölk'],
          reason: line,
        );
      }
    });

    test('a food word in a sentence broken over lines is not a row', () async {
      for (final lines in [
        ['Strö sedan över', 'hasselnötter', 'och servera genast.'],
        ['Vispa därefter ihop', '3 ägg', 'och häll över kakan.'],
        ['Låt kakan svalna.', 'Hasselnötter', 'och mandel strös över.'],
      ]) {
        expect(
          rowsOf(await belowMethod(lines)),
          ['2 dl grädde', '1 dl mjölk'],
          reason: lines.join(' / '),
        );
      }
    });
  });

  group('rows above the first measured row, no header', () {
    for (final (above, rows) in [
      (['Räkor', 'Smör'], ['räkor', 'smör']),
      (['Räkor', 'Nougat'], ['räkor', 'nougat']),
      (['4 portioner', 'Räkor'], ['räkor']),
      (['Ål', 'Smör'], ['ål', 'smör']),
      (['Is', 'Smör'], ['is', 'smör']),
    ]) {
      test('$above', () async {
        final recipe = await parse([
          'Provrätt',
          '',
          ...above,
          '2 dl grädde',
          '1 dl mjölk',
          '',
          'Gör så här',
          ..._steps,
        ]);

        expect(rowsOf(recipe), [...rows, '2 dl grädde', '1 dl mjölk']);
        expect(recipe.title, 'Provrätt');
      });
    }

    for (final title in [
      ['Pannkakor'],
      ['Pannkakor', 'Pannkakor:'],
    ]) {
      test('$title ends the list, the tagline is no row', () async {
        final recipe = await parse([
          ...title,
          'Snabbt och gott',
          '3 dl vetemjöl',
          '6 dl mjölk',
          '',
          'Gör så här',
          ..._steps,
        ]);

        expect(rowsOf(recipe), ['3 dl vetemjöl', '6 dl mjölk']);
        expect(recipe.title, 'Pannkakor');
      });
    }

    test('the title and the page words above the list stay out', () async {
      final recipe = await parse([
        'Räkpasta',
        '',
        'Middag',
        '4 portioner',
        '2 dl grädde',
        '1 dl mjölk',
        '',
        'Gör så här',
        ..._steps,
      ]);

      expect(rowsOf(recipe), ['2 dl grädde', '1 dl mjölk']);
      expect(recipe.title, 'Räkpasta');
    });
  });
}
