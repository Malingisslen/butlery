/// Every food the table points at has energy that fits its own protein, fat,
/// carbohydrate and fibre, so a row read from the wrong column shows.
library;

import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('energy fits the macros for every food the table uses', () {
    final foods = {
      for (final f
          in (jsonDecode(
                    File(
                      'assets/data/livsmedel_naring.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['foods']
              as List<dynamic>)
        (f as Map<String, dynamic>)['id'] as int: f,
    };
    final table = csv.decode(
      File(
        'docs/tagging/data/Butlery_Ingredients_NUTRITION.csv',
      ).readAsStringSync(),
    );
    final idColumn = table.first.indexOf('lv_food_id');
    final used = {
      for (final row in table.skip(1)) ?int.tryParse('${row[idColumn]}'),
    };

    final off = <String>[];
    for (final id in used) {
      final food = foods[id]!;
      // Drinks with alcohol carry energy the listed macros do not hold.
      if ('${food['name']}'.contains('vol. %')) continue;
      num of(String key) => (food[key] as num?) ?? 0;
      final estimate =
          4 * of('protein') + 4 * of('carbs') + 9 * of('fat') + 2 * of('fiber');
      final slack = 30 + 0.2 * of('kcal');
      if ((of('kcal') - estimate).abs() > slack) {
        off.add('$id ${food['name']}: ${of('kcal')} mot ${estimate.round()}');
      }
    }
    expect(off, isEmpty);
  });
}
