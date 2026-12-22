import 'package:butlery/services/ingredients/product_marks.dart';
import 'package:flutter_test/flutter_test.dart';

/// BUT-2637: however a row lists what it is free from, no word may be lost: a
/// row that loses "gluten" is matched with a product that contains it.
void main() {
  const stems = [
    'gluten',
    'laktos',
    'mjölk',
    'ägg',
    'nöt',
    'soja',
    'socker',
    'jäst',
  ];

  void expectAll(String row, List<String> freeFrom) => expect(
    ProductMarks.of(row).marks,
    containsAll([for (final stem in freeFrom) '${stem}fri']),
    reason: row,
  );

  test('a list of two keeps both words in every spelling', () {
    for (final a in stems) {
      for (final b in stems.where((s) => s != a)) {
        for (final row in [
          '$a- och ${b}fri kaka',
          'kaka ($a- och ${b}fri)',
          '$a- & ${b}fritt bröd',
          '$a-/${b}fri kaka',
          '$a/${b}fri kaka',
          '$a-${b}fri kaka',
          'kaka utan $a och $b',
          'kaka fri från $a, $b',
          if (a == 'gluten' || a == 'laktos') '$a och ${b}fri kaka',
        ]) {
          expectAll(row, [a, b]);
        }
      }
    }
  });

  test('a list of three keeps all three', () {
    for (final a in stems) {
      for (final b in stems.where((s) => s != a)) {
        for (final c in stems.where((s) => s != a && s != b)) {
          for (final row in [
            '$a-, $b- och ${c}fri kaka',
            '$a/$b/${c}fri kaka',
            if ({a, b}.intersection({'gluten', 'laktos'}).isNotEmpty)
              '$a, $b och ${c}fri kaka',
          ]) {
            expectAll(row, [a, b, c]);
          }
        }
      }
    }
  });

  test('a food listed beside a free-from product is not a mark', () {
    expect(ProductMarks.of('mjölk och äggfri majonnäs').marks, {'äggfri'});
    expect(ProductMarks.of('mjölk, ägg och glutenfri pasta').marks, {
      'glutenfri',
    });
    expect(ProductMarks.of('nöt- och fläskfärs (glutenfri)').marks, {
      'glutenfri',
    });
  });
}
