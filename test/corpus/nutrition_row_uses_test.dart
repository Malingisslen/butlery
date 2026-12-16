/// Counts, per nutrition row, how many verified corpus recipes use it, and
/// writes `docs/tagging/data/nutrition_row_uses.csv` (row key and count
/// only: nothing per book or recipe). The admin view's tab Näring shows the
/// most used rows first.
///
/// Script shaped as a test (the calculator reaches Flutter code), skipped
/// unless `WRITE_NUTRITION_ROW_USES=1`. The corpus is copyrighted and stays
/// outside the repo, so nothing here runs in CI:
///
/// ```
/// BUTLERY_CORPUS_DIR=<dir>/corpus WRITE_NUTRITION_ROW_USES=1 \
///   flutter test test/corpus/nutrition_row_uses_test.dart
/// ```
///
/// Then `dart run tools/nutrition_table_build.dart` puts the counts in
/// `naring_granskning.json`.
@Tags(['corpus-tools'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

import '../../tools/corpus/corpus_models.dart';
import '../../tools/corpus/corpus_paths.dart';
import '../../tools/nutrition_review_data.dart' as review;
import '../../tools/nutrition_table_build.dart' show parseCsv;

const _nutritionCsv = 'docs/tagging/data/Butlery_Ingredients_NUTRITION.csv';
const _ingredientsCsv = 'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv';

void main() {
  test('nutrition row uses over the verified corpus', () {
    if (Platform.environment['WRITE_NUTRITION_ROW_USES'] != '1') return;
    final paths = CorpusPaths.resolve();
    if (!paths.exists) fail('Corpus root not found: ${paths.root}.');
    final table = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
    final calculator = NutritionCalculator(table: table);

    // The table holds a food row under its Swedish name (the ingredient's
    // for a row with an id), so that name leads back to the row.
    final swedish = {
      for (final r in parseCsv(File(_ingredientsCsv).readAsStringSync()))
        r['id']!.trim(): r['swedish']!.trim(),
    };
    final rowByTableKey = <String, String>{};
    for (final r in parseCsv(File(_nutritionCsv).readAsStringSync())) {
      final id = r['ingredient_id']!.trim();
      final name = id.isEmpty ? r['name']!.trim() : swedish[id];
      if (name == null || name.isEmpty) continue;
      rowByTableKey[NutritionKey.lookupKey(name)] = review.rowKey(r);
    }

    final recipesByRow = <String, Set<String>>{};
    var direct = 0;
    var attributed = 0;
    for (final dir in paths.books()) {
      final book = dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      for (final e in paths.recipeEntries(book)) {
        final gold = readGoldRecipe(File(e.goldPath));
        if (gold == null || !gold.verified) continue;
        final summary = calculator.calculate(
          ingredients: [
            for (final i in gold.ingredients)
              RecipeIngredient(name: '', raw: i.originalLine),
          ],
          portions: null,
        );
        for (final line in summary.lines) {
          if (line.status != NutritionLineStatus.counted || line.relative) {
            continue;
          }
          direct++;
          final key = calculator.tableKey(line.name);
          final row = key == null ? null : rowByTableKey[key];
          if (row == null) continue;
          attributed++;
          recipesByRow.putIfAbsent(row, () => {}).add('$book/${e.recipeId}');
        }
      }
    }
    // Every line the table counted directly must land on a row; a gap means
    // the name the table is keyed by and the row's name have drifted apart.
    expect(attributed, direct, reason: 'counted lines without a row');
    final keys = recipesByRow.keys.toList()..sort();
    final out = StringBuffer('key,uses\n');
    for (final k in keys) {
      out.writeln('${_csvCell(k)},${recipesByRow[k]!.length}');
    }
    File(review.usesPath).writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('${keys.length} rader använda, $attributed rader i recepten.');
  });
}

String _csvCell(String value) => value.contains(RegExp(r'[",\n]'))
    ? '"${value.replaceAll('"', '""')}"'
    : value;
