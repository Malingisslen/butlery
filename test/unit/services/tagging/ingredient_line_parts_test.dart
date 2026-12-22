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
  });
}
