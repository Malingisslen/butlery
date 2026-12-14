/// Measures how much of each verified corpus recipe the nutrition calculator
/// can count, reading every line the way the app reads a pasted line.
///
/// Script shaped as a test (the calculator reaches Flutter code), tagged
/// `corpus-tools` and skipped unless `RUN_CORPUS_NUTRITION=1`. Run it through
/// `tools/corpus_nutrition_eval.dart`. The corpus is copyrighted and stays
/// outside the repo, so nothing here can run in CI.
@Tags(['corpus-tools'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

import '../../tools/corpus/corpus_models.dart';
import '../../tools/corpus/corpus_paths.dart';

bool get _shouldRun => Platform.environment['RUN_CORPUS_NUTRITION'] == '1';

/// A fixed quarter of the recipes is held out: names and rules are added from
/// the rest only, so the held-out share shows whether the gain is general.
bool isHeldOut(String recipeId) {
  var h = 0;
  for (final c in recipeId.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h % 4 == 0;
}

class _Row {
  final String id;
  final bool heldOut;
  final bool hasPortions;
  final bool reliable;
  final int optionalLines;
  final Map<NutritionLineStatus, int> counts;
  final List<String> missingLines;
  _Row(
    this.id,
    this.heldOut,
    this.hasPortions,
    this.reliable,
    this.optionalLines,
    this.counts,
    this.missingLines,
  );

  int get countable => counts.entries
      .where((e) => e.key != NutritionLineStatus.skipped)
      .fold(0, (a, e) => a + e.value);
  int get counted => counts[NutritionLineStatus.counted] ?? 0;
  int get estimated => counts[NutritionLineStatus.estimated] ?? 0;
  double get share => countable == 0 ? 0 : (counted + estimated) / countable;
  double get countedShare => countable == 0 ? 0 : counted / countable;
}

void main() {
  test('nutrition coverage over the verified corpus', () {
    if (!_shouldRun) return;
    final paths = CorpusPaths.resolve();
    if (!paths.exists) fail('Corpus root not found: ${paths.root}.');
    final table = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
    final calculator = NutritionCalculator(table: table);
    final rows = <_Row>[];
    final missingNames = <String, int>{};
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
          portions: int.tryParse(
            RegExp(r'\d+').firstMatch(gold.portions ?? '')?.group(0) ?? '',
          ),
        );
        final counts = <NutritionLineStatus, int>{};
        final missing = <String>[];
        for (final l in summary.lines) {
          counts[l.status] = (counts[l.status] ?? 0) + 1;
          if (l.status == NutritionLineStatus.noMatch ||
              l.status == NutritionLineStatus.noAmount) {
            missing.add(l.name);
            // Held-out recipes never feed the list of names to add.
            if (!isHeldOut('$book/${e.recipeId}')) {
              final key =
                  '${l.name} [${l.status == NutritionLineStatus.noMatch ? 'ingen träff' : 'mängd saknas'}]';
              missingNames[key] = (missingNames[key] ?? 0) + 1;
            }
          }
        }
        final id = '$book/${e.recipeId}';
        rows.add(
          _Row(
            id,
            isHeldOut(id),
            summary.basePortions != null,
            summary.isReliable,
            summary.lines.where((l) => l.optional).length,
            counts,
            missing,
          ),
        );
      }
    }
    final report = <String, dynamic>{
      'all': _stats(rows),
      'heldOut': _stats(rows.where((r) => r.heldOut).toList()),
      'rest': _stats(rows.where((r) => !r.heldOut).toList()),
      'missingNames':
          (missingNames.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .map((e) => '${e.value}\t${e.key}')
              .toList(),
    };
    final out = Platform.environment['NUTRITION_EVAL_REPORT'];
    if (out != null && out.isNotEmpty) {
      File(out).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(report),
      );
    }
    // ignore: avoid_print
    print(
      const JsonEncoder.withIndent('  ').convert({
        'all': report['all'],
        'heldOut': report['heldOut'],
        'rest': report['rest'],
      }),
    );
  });
}

Map<String, dynamic> _stats(List<_Row> rows) {
  final scored = rows.where((r) => r.countable > 0).toList();
  double pct(int n) => scored.isEmpty ? 0 : 100.0 * n / scored.length;
  final shares = scored.map((r) => r.share).toList()..sort();
  var lines = 0,
      counted = 0,
      estimated = 0,
      skipped = 0,
      noMatch = 0,
      noAmount = 0;
  for (final r in rows) {
    counted += r.counted;
    estimated += r.estimated;
    skipped += r.counts[NutritionLineStatus.skipped] ?? 0;
    noMatch += r.counts[NutritionLineStatus.noMatch] ?? 0;
    noAmount += r.counts[NutritionLineStatus.noAmount] ?? 0;
  }
  lines = counted + estimated + skipped + noMatch + noAmount;
  return {
    'recipes': rows.length,
    'scoredRecipes': scored.length,
    'medianShare': shares.isEmpty ? 0 : shares[shares.length ~/ 2],
    'pctAtLeast90': pct(scored.where((r) => r.share >= 0.9).length),
    'pctAtLeast90CountedOnly': pct(
      scored.where((r) => r.countedShare >= 0.9).length,
    ),
    'pctAtLeast80': pct(scored.where((r) => r.share >= 0.8).length),
    'pctShowsFigure': rows.isEmpty
        ? 0
        : 100.0 * rows.where((r) => r.reliable).length / rows.length,
    'pctStoppedByWeightRule': rows.isEmpty
        ? 0
        : 100.0 *
              rows.where((r) => !r.reliable && r.share >= 0.8).length /
              rows.length,
    'pctFullyCounted': pct(scored.where((r) => r.share >= 1).length),
    'pctBelow50': pct(scored.where((r) => r.share < 0.5).length),
    'pctOnlySkipped': rows.isEmpty
        ? 0
        : 100.0 * rows.where((r) => r.countable == 0).length / rows.length,
    'lines': lines,
    'counted': counted,
    'estimated': estimated,
    'skipped': skipped,
    'noMatch': noMatch,
    'noAmount': noAmount,
    'optionalLines': rows.fold<int>(0, (a, r) => a + r.optionalLines),
    'skippedShare': lines == 0 ? 0 : 100.0 * skipped / lines,
    'estimatedShare': lines == 0 ? 0 : 100.0 * estimated / lines,
  };
}
