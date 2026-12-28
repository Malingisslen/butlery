import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const known = {
    'sik', 'mal', 'mage', 'florsocker', 'spiskummin', 'fläskfärs', //
    'sallad', 'buljong', 'choklad', 'kex', 'ris', 'smör', 'potatis', 'salt',
    'peppar', 'mjölk', 'vatten',
  };

  List<String> names(String line) => [
    for (final n in IngredientLineParts.read(
      line,
      additionalKnown: known,
    ).names)
      n.normalized,
  ];

  for (final (line, expected) in [
    // A food cut out of a describing word or a brand is no food of the line.
    ('1 1/2 dl siktat florsocker', ['florsocker']),
    ('1 krm mald spiskummin', ['spiskummin']),
    ('300 g mager fläskfärs', ['fläskfärs']),
    ('2 dl Risenta müsli', ['risenta müsli']),
    // Cut out of a food's own name it stays, and the food is read as well.
    ('1 burk salladskrabba (ca 175 g)', ['sallad', 'salladskrabba']),
    // An English word that ends like a Swedish plural is no plural.
    ('1 cup beer', ['beer']),
    ('2 tbsp peanut butter', ['peanut butter']),
    // A line fully read the first time is not read again in shorter pieces.
    ('1 1/4 liter svag buljong', ['svag buljong']),
    ('1 kg potatis', ['potatis']),
    ('salt och peppar', ['salt', 'peppar']),
    ('2 dl vatten, mjölk', ['vatten', 'mjölk']),
    // An English description leaves; any other word keeps the row as written.
    ('1 egg, lightly beaten', ['egg']),
    ('1 cup flour (plus more for dusting)', ['flour']),
    ('1 egg, peeled zebu', ['egg, peeled zebu', 'egg peeled zebu']),
    ('2 cloves garlic, minced', ['garlic']),
    ('100 g smör', ['smör']),
    // A food in a parenthesis is read, one that is left out is not.
    ('2 dl ris (med mjölk)', ['ris (med mjölk)', 'mjölk']),
    ('2 dl ris (utan mjölk)', ['ris']),
    ('2 dl ris (till mjölk)', ['ris']),
    ('2 dl vatten. smör', ['vatten', 'smör']),
    ('2 dl ris (ej mjölk)', ['ris']),
    ('2 dl ris (inte mjölk)', ['ris']),
    ('2 dl ris (utan salt, mjölk)', ['ris']),
    ('2 dl ris (för mjölk)', ['ris']),
    ('2 dl ris (se mjölk)', ['ris']),
    ('2 dl ris (salt eller zorbin)', ['ris', 'salt', 'zorbin)']),
    ('2 dl ris (salt, zorbin)', ['ris', 'salt']),
    ('2 dl ris (eller salt)', ['ris', 'salt']),
    // The split at "eller" keeps what it found and the main food is added.
    (
      '2 dl sik (ris, smör eller potatis)',
      ['potatis)', 'potatis', 'ris', 'smör', 'sik'],
    ),
    ('2 dl ris (till salt, mjölk)', ['ris', 'mjölk']),
    ('2 dl ris (mjölk till salt)', ['ris', 'mjölk']),
    ('2 dl ris (mjölk utan salt, smör)', ['ris', 'mjölk', 'smör']),
    ('2 dl ris (for example mjölk)', ['ris', 'mjölk']),
    for (final word in ['without', 'not', 'no', 'for', 'see', 'instead'])
      ('2 dl ris ($word mjölk)', ['ris']),
    ('2 dl ris eller potatis (med mjölk)', ['ris', 'potatis', 'mjölk']),
  ]) {
    test('"$line" names $expected', () {
      expect(names(line), unorderedEquals(expected));
    });
  }

  test('a name already read keeps the text it was read from', () {
    final read = IngredientLineParts.read(
      '2 1/2 dl varm mjölk',
      additionalKnown: known,
    );
    expect(read.names, [(parsed: 'mjölk', normalized: 'mjölk')]);
  });

  test('one name is no choice, two are', () {
    List<String>? choice(String line) => IngredientLineParts.read(
      line,
      additionalKnown: known,
    ).choice?.map((c) => c.label).toList();
    expect(choice('50 g smör'), isNull);
    expect(choice('50 g smör eller choklad'), ['smör', 'choklad']);
    // The milk belongs to neither option, so there is nothing to choose.
    expect(choice('50 g smör (eller choklad)'), isNotNull);
    expect(choice('2 dl ris eller potatis'), isNotNull);
    expect(choice('2 dl ris eller potatis (med mjölk)'), isNull);
  });

  test('the food before "with" is a name of its own, before "med" the lookup '
      'finds it', () {
    expect(
      names('2 dl ris med potatis'),
      unorderedEquals(['ris med potatis', 'potatis']),
    );
    expect(names('ris with smör'), contains('ris'));
  });

  group('splitNames', () {
    Set<String> splits(String raw, Set<String> known) =>
        IngredientLineParts.splitNames(raw, additionalKnown: known);

    test('finds a name written as two words, three letters each at least', () {
      expect(splits('kebab krydda', {'kebabkrydda'}), {'kebabkrydda'});
      expect(splits('2 dl vin bär', {'vinbär'}), {'vinbär'});
      expect(splits('300 g ox filé', {'oxfilé'}), isEmpty);
      expect(splits('kål ox', {'kålox'}), isEmpty);
    });

    test('never joins across anything but one space', () {
      for (final raw in ['havre, mjölk', 'havre-mjölk', 'havre och mjölk']) {
        expect(splits(raw, {'havremjölk'}), isEmpty, reason: raw);
      }
    });

    test('only the names in joins are read as one', () {
      List<String> names(Set<String> joins) => [
        for (final part in IngredientLineParts.read(
          '100 g pasta skålor',
          additionalKnown: {'pasta', 'pastaskålor'},
          joins: joins,
        ).names)
          part.normalized,
      ];
      expect(names({'pastaskålor'}), ['pastaskålor']);
      expect(names({}), isNot(contains('pastaskålor')));
    });
  });

  group('light margarine', () {
    const margarineKnown = {...known, 'margarin', 'lättmargarin'};
    List<String> readNames(String line) => [
      for (final n in IngredientLineParts.read(
        line,
        additionalKnown: margarineKnown,
      ).names)
        n.normalized,
    ];

    test('rewrites light margarine forms and preserves inner parentheses', () {
      expect(readNames('50 g margarin (lätt)'), ['lättmargarin']);
      expect(readNames('50 g margarin (light)'), ['lättmargarin']);
      expect(readNames('50 g margarine (low fat)'), ['lättmargarin']);
      expect(readNames('50 g low-fat margarine'), ['lättmargarin']);
      expect(readNames('50 g lätt växtmargarin'), ['lättmargarin']);
      expect(readNames('50 g margarin, lätt'), ['lättmargarin']);
      expect(readNames('50 g margarine, softened, low fat'), ['lättmargarin']);
      expect(readNames('50 g margarine (unsalted, low fat)'), ['lättmargarin']);
      expect(
        readNames('50 g margarin (lätt) eller smör'),
        unorderedEquals(['lättmargarin', 'smör']),
      );
      expect(
        readNames('50 g margarin (lätt, smör)'),
        unorderedEquals(['lättmargarin', 'smör']),
      );
      expect(readNames('50 g margarin (lätt, utan smör)'), ['lättmargarin']);
    });

    test('keeps preparation words on ordinary margarine', () {
      expect(readNames('50 g margarin, lätt smält'), ['margarin']);
      expect(readNames('50 g margarin (lättsaltat)'), ['margarin']);
    });
  });
}
