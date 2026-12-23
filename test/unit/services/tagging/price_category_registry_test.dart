// Everyday food priced as a luxury keeps a recipe from ever being
// "budgetvänlig" (BUT-2559).
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

/// Premium whatever the registry's rough price says.
const _luxuries = {
  'caviar-sturgeon',
  'goose-liver',
  'kalix-lojrom',
  'pheasant-breast',
};

void main() {
  test('premium is what costs more than 180 kr per kilo', () {
    final rows = csv.decode(
      File(
        'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv',
      ).readAsStringSync(),
    );
    final header = rows.first.map((c) => '$c').toList();
    String cell(List<dynamic> row, String column) =>
        row[header.indexOf(column)].toString().trim();

    final tooCheap = <String>[
      for (final row in rows.skip(1))
        if (row.length == header.length &&
            cell(row, 'price_category') == 'premium' &&
            !cell(row, 'group').startsWith('spice') &&
            !_luxuries.contains(cell(row, 'id')))
          if ((double.tryParse(cell(row, 'avg_price_sek')) ?? 0) case final p
              when p > 0 && p <= 180)
            '${cell(row, 'id')} ($p kr)',
    ];

    final tooDear = <String>[
      for (final row in rows.skip(1))
        if (row.length == header.length &&
            cell(row, 'price_category') != 'premium' &&
            !cell(row, 'group').startsWith('spice'))
          if ((double.tryParse(cell(row, 'avg_price_sek')) ?? 0) case final p
              when p > 180)
            '${cell(row, 'id')} ($p kr)',
    ];

    final classes = {
      for (final row in rows.skip(1))
        if (row.length == header.length)
          cell(row, 'id'): cell(row, 'price_category'),
    };
    for (final id in _luxuries) {
      expect(classes[id], 'premium', reason: id);
    }

    expect(rows.length, greaterThan(2000));
    expect(tooDear, isEmpty);
    expect(tooCheap, isEmpty);
  });
}
