import 'package:butlery/services/tagging/merged_row.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (row, pieces) in [
    (
      '1 kg mjölig potatis 2–3 dl mjölk 1 klick smör',
      ['1 kg mjölig potatis', '2–3 dl mjölk', '1 klick smör'],
    ),
    ('2 dl olja 3 dl vatten', ['2 dl olja', '3 dl vatten']),
    // A food that ends in x is no "2 x 125 g".
    ('4 dl kex 2 dl mjölk', ['4 dl kex', '2 dl mjölk']),
    // One amount with a unit is enough when three foods have a number.
    ('2 ägg 3 tomater 1 dl olja', ['2 ägg', '3 tomater', '1 dl olja']),
    // "1 lök" is an onion, not a litre, and "1 gädda" is no gram.
    ('1 kg potatis 1 lök 2 dl olja', ['1 kg potatis', '1 lök', '2 dl olja']),
    (
      '1 kg potatis 1 gädda 2 dl olja',
      ['1 kg potatis', '1 gädda', '2 dl olja'],
    ),
    // What stands in parentheses is said about the food before it.
    (
      '1 dl olja (ca 2 dl raps) 3 dl vatten',
      [
        '1 dl olja (ca 2 dl raps)',
        '3 dl vatten',
      ],
    ),
  ]) {
    test('"$row" holds ${pieces.length} ingredients', () {
      expect(MergedRow.pieces(row), pieces);
      expect(MergedRow.isMerged(row), isTrue);
    });
  }

  for (final row in [
    '1 kg potatis',
    '2 ägg 3 tomater',
    '1 burk tomater 400 g',
    '400 g 2 burkar tomater',
    '1 msk + 1 tsk olja',
    '2 burkar tomater x 2 dl',
    '1 dl grädde eller 1 dl mjölk',
    'grädde 40 % 2 dl',
  ]) {
    test('"$row" is one ingredient', () {
      expect(MergedRow.pieces(row), [row]);
      expect(MergedRow.isMerged(row), isFalse);
    });
  }
}
