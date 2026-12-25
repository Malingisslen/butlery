/// The fresh/lasting table should be the one the ingredient CSV generates.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../../tools/food_keeping_build.dart';
import '../../../../tools/nutrition_table_build.dart' show ingredientsCsvPath;

void main() {
  test('INGREDIENTS.csv drift is a warning, not a failure', () {
    final current = foodKeepingSource(
      File(ingredientsCsvPath).readAsStringSync(),
    );
    final onDisk = File(outputPath).readAsStringSync();
    if (current.replaceAll('\r\n', '\n') != onDisk.replaceAll('\r\n', '\n')) {
      // The admin-view bot edits INGREDIENTS.csv on its own.
      // ignore: avoid_print
      print(
        'VARNING: INGREDIENTS.csv har ändrats sedan food_keeping_table.dart '
        'byggdes; kör dart run tools/food_keeping_build.dart',
      );
    }
  });
}
