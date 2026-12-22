/// BUT-2632: a row of the ingredient list stays, whatever label the line
/// classifier gave it. Rows stand a blank line apart here, the way a page's
/// list items read as text, so no neighbour vouches for them.
library;

import 'package:flutter_test/flutter_test.dart';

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
}
