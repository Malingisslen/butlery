/// BUT-2632: a row of the ingredient list stays, whatever label the line
/// classifier gave it. Rows stand a blank line apart here, the way a page's
/// list items read as text, so no neighbour vouches for them.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';

ParsedRecipeStructure _parse(List<String> lines) =>
    SwedishLineClassifier.instance.parseStructure(lines.join('\n\n'));

const _method = [
  'Gör så här',
  'Blanda allt i en stor bunke och låt stå en stund.',
  'Grädda i ugnen i 20 minuter tills ytan har fått färg.',
];

void main() {
  for (final header in [
    'Ingredienser',
    'Ingredienser, 8 portioner',
    'Ingredienser (4 port)',
    'Detta behövs:',
  ]) {
    test('rows under "$header" stay', () {
      const rows = [
        'Smör till formen',
        '2 dl grädde',
        '2 portabellosvampar',
        'Räkor',
        'smör, till stekning',
        'Nougat',
        'Rapsolja och lite smör till stekning av fisken',
        'Olivolja och smör till stekning.',
        'Smör, gärna rumsvarmt till formen',
        'Naan',
      ];

      expect(_parse(['Provrätt', header, ...rows, ..._method]).ingredients, [
        ...rows,
      ]);
    });
  }

  // BUT-2697.
  for (final word in NeverFoodRows.headings) {
    for (final heading in [
      '${word[0].toUpperCase()}${word.substring(1)}',
      '$word:',
    ]) {
      test('rows with no amount over "$heading" stay, with no list header', () {
        for (final list in [
          ['räkor', heading, 'hallon', '2 dl grädde', '3 ägg'],
          ['räkor', 'hallon', heading, '2 dl grädde', '3 ägg'],
        ]) {
          for (final gap in ['\n', '\n\n']) {
            final structure = SwedishLineClassifier.instance.parseStructure(
              ['Provrätt', ...list, ..._method].join(gap),
            );

            expect(structure.ingredients, [
              'räkor',
              'hallon',
              '2 dl grädde',
              '3 ägg',
            ]);
            expect(structure.ingredientSections.first, isNull);
            expect(structure.ingredientSections.last?.toLowerCase(), word);
          }
        }
      });
    }
  }

  test('a word that opens on "h" or "tim" is not a cooking time', () {
    const rows = [
      '2 hg räkor',
      '2 hela ägg',
      '3 hasselnötter',
      '3 timjankvistar',
      '5 minimorötter',
    ];
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      ...rows,
      ..._method,
    ]);

    expect(structure.ingredients, rows);
    expect(structure.totalTime, isNull);
    // Touching lines, and no header at all.
    expect(
      SwedishLineClassifier.instance
          .parseStructure(['Provrätt', ...rows, ..._method].join('\n'))
          .ingredients,
      rows,
    );
  });

  test('times are still read', () {
    for (final (text, minutes) in [
      ('30 min', 30),
      ('30 min.', 30),
      ('45 minuter', 45),
      ('2 h', 120),
      ('1 timme', 60),
      ('2 timmar', 120),
      ('2 tim', 120),
      ('30 mins', 30),
      ('30 minutes', 30),
      ('2 hrs', 120),
      ('1 hour', 60),
      ('2 hours', 120),
      ('2 timer', 120),
    ]) {
      expect(
        _parse(['Provrätt', text, 'Ingredienser', '2 dl mjölk']).totalTime,
        Duration(minutes: minutes),
        reason: text,
      );
    }
  });

  test('a food counted in portions is a row, a yield is not', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '4 port',
      '2 dl grädde',
      '1 portion ris',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', '1 portion ris']);
    expect(structure.portions, 4);
  });

  test('a line that names a food and a yield is both', () {
    for (final (text, portions) in [
      ('Sallad för 4 personer', 4),
      ('Räknudlar för 4 personer', 4),
      ('Räkpasta för 2 portioner', 2),
      ('Pasta för 1 person', 1),
    ]) {
      final structure = _parse([
        'Provrätt',
        'Ingredienser',
        text,
        '2 dl grädde',
        ..._method,
      ]);

      expect(structure.ingredients, [text, '2 dl grädde'], reason: text);
      expect(structure.portions, portions, reason: text);
    }
  });

  test('a yield that names no food is only a yield', () {
    for (final text in [
      'Recept för 4 personer',
      'För 4 personer',
      '4 portioner',
    ]) {
      final structure = _parse([
        'Provrätt',
        'Ingredienser',
        text,
        '2 dl grädde',
        ..._method,
      ]);

      expect(structure.ingredients, ['2 dl grädde'], reason: text);
      expect(structure.portions, 4, reason: text);
    }
  });

  test('an amount row that also states a yield or a time is a row', () {
    for (final (row, portions, minutes) in [
      ('2 dl ris till 4 personer', 4, null),
      ('2 dl ris för 4 personer', 4, null),
      ('2 portabellosvampar för 4 personer', 4, null),
      ('1 portabellosvamp för 4 personer', 4, null),
      ('Kokt pasta till 4 personer', 4, null),
      ('2 portabellosvampar, stekta 5 min', null, 5),
      ('1 portion ris', null, null),
    ]) {
      final structure = _parse([
        'Provrätt',
        'Ingredienser',
        row,
        '2 dl grädde',
        ..._method,
      ]);

      expect(structure.ingredients, [row, '2 dl grädde'], reason: row);
      expect(structure.portions, portions, reason: row);
      expect(
        structure.totalTime,
        minutes == null ? null : Duration(minutes: minutes),
        reason: row,
      );
    }
  });

  test('a yield or a time line alone is never a row', () {
    for (final text in [
      '8 - 10 portioner',
      '8-10 portioner, 45 min',
      '1 1/2 timme',
      'ca 30 min',
      '1 tim 30 min',
    ]) {
      expect(
        _parse([
          'Provrätt',
          'Ingredienser',
          text,
          '2 dl grädde',
          ..._method,
        ]).ingredients,
        ['2 dl grädde'],
        reason: text,
      );
    }
  });

  test('the page\'s own yield outranks one a row states', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '6 portioner',
      '2 dl ris till 4 personer',
      ..._method,
    ]);

    expect(structure.portions, 6);
  });

  test('rows with no header over them stay once a measured row opened', () {
    final structure = _parse([
      'Provrätt',
      '2 dl grädde',
      'Räkor',
      'Riven ost',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Räkor', 'Riven ost']);
  });

  test('a row that opens like a step stays between the rows', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      'Smält smör',
      'Räkor',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Smält smör', 'Räkor']);
  });

  test('one sentence among the rows does not end the list', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      'Vispa grädden lätt innan du mäter upp den.',
      'Räkor',
      '3 ägg',
      'Riven ost',
      ..._method,
    ]);

    expect(structure.ingredients, [
      '2 dl grädde',
      'Räkor',
      '3 ägg',
      'Riven ost',
    ]);
  });

  test('page text, a nutrition box and lone units are not rows', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      'Minska',
      '4',
      'port',
      'Öka',
      '2 dl grädde',
      'st',
      'Prenumerera på vårt nyhetsbrev',
      'Adress: Provgatan 36',
      'Näringsvärde per portion',
      'Protein 6 g',
      'Räkor',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Räkor']);
  });

  test('"Port" is the drink unless a bare number stands over it', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      'Port',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Port']);
  });

  test('an amount of a pictured food is a row', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      '2 🦐',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', '2 🦐']);
  });

  test('a yield that names a food does not bring the recipe card along', () {
    final structure = _parse([
      'Provplättar',
      '10 pannkakor',
      '30 minuter',
      'Enkel',
      'Frukost',
      '3 ägg',
      'Smör till stekning',
      ..._method,
    ]);

    expect(structure.ingredients, [
      '10 pannkakor',
      '3 ägg',
      'Smör till stekning',
    ]);
  });

  test('the method and the page after it are not rows', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      'Räkor',
      ..._method,
      'Provkrogen är helt vegansk',
      'Kafé Exempel',
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Räkor']);
  });

  test('below the method a new part needs its heading', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      ..._method,
      'Provsås:',
      '1 dl majonnäs',
      'Räkor',
      ..._method,
      // A comment, and a shop's offers: the amounts are read, what stands
      // around them is not.
      'Svar till',
      '2 dl mjölk',
      'Skrivet av Prov',
      'Ändra',
    ]);

    expect(structure.ingredients, [
      '2 dl grädde',
      '1 dl majonnäs',
      'Räkor',
      '2 dl mjölk',
    ]);
  });

  test('a counted row below the method stays without a heading', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      ..._method,
      'Svar till',
      // No unit, and nut only inside the word: the classifier alone drops it.
      '2 nötkluster',
      'Skrivet av Prov',
    ]);

    expect(structure.ingredients, ['2 dl grädde', '2 nötkluster']);
  });

  test('a row between two measured rows stays anywhere on the page', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      ..._method,
      '1 dl dill',
      'Räkor',
      '1 dl mjölk',
    ]);

    expect(structure.ingredients, [
      '2 dl grädde',
      '1 dl dill',
      'Räkor',
      '1 dl mjölk',
    ]);
  });

  test('a method with no heading ends the list', () {
    final structure = _parse([
      'Provrätt',
      '2 dl grädde',
      'Räkor',
      ..._method.skip(1),
      'Kafé Exempel',
    ]);

    expect(structure.ingredients, ['2 dl grädde', 'Räkor']);
  });

  test('headings keep their decided reading', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      // BUT-2626: a heading, and no ingredient.
      'Räkor:',
      '1 citron',
      // BUT-2242: a row that lost its amount.
      'Mjölk:',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', '1 citron', 'Mjölk']);
    expect(structure.ingredientSections, [null, 'Räkor', 'Räkor']);
  });

  group('short rows (BUT-2636)', () {
    for (final row in ['Öl', 'Ål', 'Te', 'Is', '🦐', '🥜']) {
      test('"$row" on a line of its own is a row', () {
        final structure = _parse([
          'Provrätt',
          'Ingredienser',
          '2 dl grädde',
          row,
          '1 dl mjölk',
          ..._method,
        ]);

        expect(structure.ingredients, ['2 dl grädde', row, '1 dl mjölk']);
      });
    }

    test('a stray word and a decoration are not', () {
      final structure = _parse([
        'Provrätt',
        'Ingredienser',
        '2 dl grädde',
        for (final line in ['ok', 'na', 'av', 'ml', '👇', '❤️', '⭐', '🍽️'])
          line,
        '1 dl mjölk',
        ..._method,
      ]);

      expect(structure.ingredients, ['2 dl grädde', '1 dl mjölk']);
    });

    test('a counted food right below the last step is a row', () {
      for (final row in ['2 nötkluster', '3 ägg', '2 pumpernickel']) {
        final structure = _parse([
          'Provrätt',
          'Ingredienser',
          '2 dl grädde',
          ..._method,
          row,
        ]);

        expect(structure.ingredients, ['2 dl grädde', row], reason: row);
        expect(structure.instructions, _method.skip(1), reason: row);
      }
    });

    for (final (name, above) in [
      ('a step with no full stop', ['Gör så här', 'Blanda allt i en bunke']),
      ('a method with no heading', _method.sublist(1)),
    ]) {
      test('counted rows in a run below $name are rows', () {
        final structure = _parse([
          'Provrätt',
          'Ingredienser',
          '2 dl grädde',
          ...above,
          '2 pumpernickel',
          '2 nötkluster',
        ]);

        expect(structure.ingredients, [
          '2 dl grädde',
          '2 pumpernickel',
          '2 nötkluster',
        ]);
      });
    }

    test('a counted food below a one-step method with no heading is a row', () {
      // Touching lines, so the step above decides the classifier's label.
      final structure = SwedishLineClassifier.instance.parseStructure(
        [
          'Provrätt',
          'Ingredienser',
          '2 dl grädde',
          _method[1],
          '2 pumpernickel',
        ].join('\n'),
      );

      expect(structure.ingredients, ['2 dl grädde', '2 pumpernickel']);
    });

    test('a step with its number, and a count of no food, are not', () {
      for (final line in [
        '2 Stek fisken',
        '3 Klart',
        '87 kommentarer',
        '12 röster',
        '21 december 2026',
      ]) {
        // Touching lines, so the steps above decide the label.
        final structure = SwedishLineClassifier.instance.parseStructure(
          [
            'Provrätt',
            'Ingredienser',
            '2 dl grädde',
            ..._method,
            line,
          ].join('\n'),
        );

        expect(structure.ingredients, ['2 dl grädde'], reason: line);
      }
    });

    test('a yield under the page\'s intro is not a row', () {
      final structure = _parse([
        'Provrätt',
        'En saftig rätt som är perfekt till fikat.',
        '8 bitar',
        '2 ägg',
        ..._method,
      ]);

      expect(structure.ingredients, ['2 ägg']);
    });

    for (final (above, rows) in [
      (['Räkor'], ['Räkor']),
      (['Smör till formen'], ['Smör till formen']),
      (['Salt och peppar'], ['Salt och peppar']),
      (['Öl'], ['Öl']),
      (['Ål'], ['Ål']),
      (['Is'], ['Is']),
      (['Räkor', 'Nougat'], ['Räkor', 'Nougat']),
      (['4 portioner', 'Räkor'], ['Räkor']),
      (['En god rätt för hela familjen.', 'Räkor'], ['Räkor']),
    ]) {
      test('$above over the first measured row, no header', () {
        final structure = _parse([
          'Provrätt',
          ...above,
          '2 dl grädde',
          '1 dl mjölk',
          ..._method,
        ]);

        expect(structure.ingredients, [...rows, '2 dl grädde', '1 dl mjölk']);
        expect(structure.title, 'Provrätt');
      });
    }

    test('what stands over the list and is no food by itself stays out', () {
      for (final above in [
        ['Krämig räkpasta med dill'],
        ['Middag', '30 min', '4 portioner'],
        ['Av Prov Provsson'],
        ['Fisk', 'Alla recept', '4 portioner'],
        ['En god rätt med räkor.'],
      ]) {
        final structure = _parse([
          'Provrätt',
          ...above,
          '2 dl grädde',
          '1 dl mjölk',
          ..._method,
        ]);

        expect(
          structure.ingredients,
          ['2 dl grädde', '1 dl mjölk'],
          reason: '$above',
        );
      }
    });

    test('a title that is a food stays the title', () {
      final structure = _parse([
        'Pannkakor',
        '3 dl vetemjöl',
        '6 dl mjölk',
        ..._method,
      ]);

      expect(structure.title, 'Pannkakor');
      expect(structure.ingredients, ['3 dl vetemjöl', '6 dl mjölk']);
    });

    test('the dish named again under the page title is no row', () {
      final structure = _parse([
        'Pannkakor - Provsajten',
        'Pannkakor',
        'Snabbt och gott',
        '3 dl vetemjöl',
        '6 dl mjölk',
        ..._method,
      ]);

      expect(structure.ingredients, ['3 dl vetemjöl', '6 dl mjölk']);
    });

    test('salted nuts stay with and without the ingredient header', () {
      for (final header in [true, false]) {
        final structure = _parse([
          'Provrätt',
          if (header) 'Ingredienser',
          'Salta jordnötter och mandlar',
          '2 dl grädde',
          ..._method,
        ]);

        expect(
          structure.ingredients,
          ['Salta jordnötter och mandlar', '2 dl grädde'],
          reason: 'header: $header',
        );
      }
    });

    test('an amount and a stray letter below the method is no row', () {
      for (final line in ['1 r', '1 t', '2 n', '1 h', '5 v']) {
        final structure = _parse([
          'Provrätt',
          'Ingredienser',
          '2 dl grädde',
          ..._method,
          line,
        ]);

        expect(structure.ingredients, ['2 dl grädde'], reason: line);
      }
    });

    test('with a header, what stands over it is not read', () {
      final structure = _parse([
        'Provrätt',
        'Räkor',
        'Ingredienser',
        '2 dl grädde',
        ..._method,
      ]);

      expect(structure.ingredients, ['2 dl grädde']);
    });
  });

  test('a photo credit inside the list is no row', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      'Foto: Anna Ek',
      '1 dl dill',
      ..._method,
    ]);

    expect(structure.ingredients, ['2 dl grädde', '1 dl dill']);
  });

  test('a heading that tells how the writer did it is no row', () {
    final structure = _parse([
      'Provrätt',
      'Ingredienser',
      '2 dl grädde',
      '1 dl dill',
      'Så här gjorde jag',
      ..._method.skip(1),
    ]);

    expect(structure.ingredients, ['2 dl grädde', '1 dl dill']);
  });
}
