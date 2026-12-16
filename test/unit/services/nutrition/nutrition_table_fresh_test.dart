/// The bundled matching table must be the one the reviewed CSV generates.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

String _sha(String path) => sha256
    .convert(
      utf8.encode(File(path).readAsStringSync().replaceAll('\r\n', '\n')),
    )
    .toString();

void main() {
  final doc =
      jsonDecode(File('assets/data/naring_matchning.json').readAsStringSync())
          as Map<String, dynamic>;

  test('naring_matchning.json is built from the current NUTRITION.csv', () {
    expect(
      doc['nutritionCsvSha256'],
      _sha('docs/tagging/data/Butlery_Ingredients_NUTRITION.csv'),
      reason: 'run dart run tools/nutrition_table_build.dart',
    );
  });

  test('INGREDIENTS.csv drift is a warning, not a failure', () {
    final current = _sha(
      'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv',
    );
    if (doc['ingredientsCsvSha256'] != current) {
      // The admin-view bot edits INGREDIENTS.csv on its own.
      // ignore: avoid_print
      print(
        'VARNING: INGREDIENTS.csv har ändrats sedan naring_matchning.json '
        'byggdes; kör dart run tools/nutrition_table_build.dart',
      );
    }
  });
}
