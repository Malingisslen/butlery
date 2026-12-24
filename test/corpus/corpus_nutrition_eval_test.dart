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
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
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

/// Why a line leaves the denominator under Malin's 16 Dec rule ("Ingår
/// inte"): the recipe gives no amount and the line is a garnish or serving
/// line, or the amount is a pinch the table cannot weigh. [broad] also
/// counts every other line without an amount, to show what the narrow rule
/// keeps out.
enum _Excluded { none, narrow, broad }

final _servingWords = RegExp(
  r'(servering|garnering|garnera|topping|dekoration|pensling|till\s+att\s+strö)',
  caseSensitive: false,
);

/// The status the measurement files a line under: salt, herbs and garnish the
/// app lists under "Ingår inte" stay out of the count as they always have,
/// and a line counted as a nearest relative is an estimate.
NutritionLineStatus _measured(NutritionLine line) {
  if (line.status == NutritionLineStatus.notIncluded && line.minor) {
    return NutritionLineStatus.skipped;
  }
  if (line.status == NutritionLineStatus.counted && line.relative) {
    return NutritionLineStatus.estimated;
  }
  return line.status;
}

_Excluded _excluded(NutritionLine line, RecipeIngredient read, String raw) {
  final status = _measured(line);
  if (status != NutritionLineStatus.noAmount &&
      status != NutritionLineStatus.noMatch &&
      status != NutritionLineStatus.notIncluded) {
    return _Excluded.none;
  }
  final unit = read.unit?.trim().toLowerCase();
  if (read.amount != null &&
      unit != null &&
      NutritionCalculator.pinchUnits.contains(unit)) {
    return _Excluded.narrow;
  }
  if (read.amount != null) return _Excluded.none;
  if (_servingWords.hasMatch(raw)) return _Excluded.narrow;
  return _Excluded.broad;
}

class _Row {
  final String id;
  final bool heldOut;
  final bool hasPortions;
  final bool reliable;
  final int optionalLines;
  final Map<NutritionLineStatus, int> counts;
  final List<String> missingLines;
  final int excludedNarrow;
  final int excludedBroad;
  final int relative;
  _Row(
    this.id,
    this.heldOut,
    this.hasPortions,
    this.reliable,
    this.optionalLines,
    this.counts,
    this.missingLines,
    this.excludedNarrow,
    this.excludedBroad,
    this.relative,
  );

  int get countable => counts.entries
      .where((e) => e.key != NutritionLineStatus.skipped)
      .fold(0, (a, e) => a + e.value);
  int get counted => counts[NutritionLineStatus.counted] ?? 0;
  int get estimated => counts[NutritionLineStatus.estimated] ?? 0;
  double get share => countable == 0 ? 0 : (counted + estimated) / countable;
  double get countedShare => countable == 0 ? 0 : counted / countable;

  /// Shares under the 16 Dec rule, where excluded lines leave the
  /// denominator; [broad] also removes every other line without an amount.
  double newShare({bool broad = false, bool countedOnly = false}) {
    final out = excludedNarrow + (broad ? excludedBroad : 0);
    final denominator = countable - out;
    if (denominator <= 0) return 0;
    // The app shows "Kunde inte räkna ut näringen" when more than a third of
    // the lines are left out, so such a recipe never reaches 90 %.
    if (out * 3 > countable) return 0;
    return (counted + (countedOnly ? 0 : estimated)) / denominator;
  }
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
    // Lines without an amount the narrow rule keeps as missing (rest only).
    final broadNames = <String, int>{};
    // Nearest-relative matches (rest only), for review: name → food.
    final relativeNames = <String, int>{};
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
          // Set to measure the gain of "Ingår inte" without the relatives.
          relatives:
              Platform.environment['NUTRITION_EVAL_NO_RELATIVES'] == null,
        );
        final counts = <NutritionLineStatus, int>{};
        final missing = <String>[];
        // The calculator returns one line per read line, in order, so the
        // reader's own amount and unit can be laid beside each result.
        final reads = <(RecipeIngredient, String)>[
          for (final i in gold.ingredients)
            for (final r in NutritionLineReader.read(
              RecipeIngredient(name: '', raw: i.originalLine),
            ))
              (r.alternatives.first, i.originalLine),
        ];
        if (reads.length != summary.lines.length) {
          fail(
            'Reader and calculator disagree on line count in ${e.recipeId}.',
          );
        }
        var excludedNarrow = 0, excludedBroad = 0, relative = 0;
        for (var n = 0; n < summary.lines.length; n++) {
          final l = summary.lines[n];
          switch (_excluded(l, reads[n].$1, reads[n].$2)) {
            case _Excluded.narrow:
              excludedNarrow++;
            case _Excluded.broad:
              excludedBroad++;
              if (!isHeldOut('$book/${e.recipeId}')) {
                broadNames[l.name] = (broadNames[l.name] ?? 0) + 1;
              }
            case _Excluded.none:
          }
          final status = _measured(l);
          counts[status] = (counts[status] ?? 0) + 1;
          if (l.isCounted && l.relative) {
            relative++;
            if (!isHeldOut('$book/${e.recipeId}')) {
              final key = '${l.name} → ${l.food!.name}';
              relativeNames[key] = (relativeNames[key] ?? 0) + 1;
            }
          }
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
            excludedNarrow,
            excludedBroad,
            relative,
          ),
        );
      }
    }
    final report = <String, dynamic>{
      'broadNoAmountNames':
          (broadNames.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .map((e) => '${e.value}\t${e.key}')
              .toList(),
      'relativeNames':
          (relativeNames.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .map((e) => '${e.value}\t${e.key}')
              .toList(),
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
    // Plan BUT-2499: under this, Malin is asked about the next step.
    expect(
      (report['heldOut'] as Map<String, dynamic>)['newPctAtLeast90Broad'],
      greaterThanOrEqualTo(60),
      reason: 'held-out recipes under 60 %: ask Malin before building on',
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
      noAmount = 0,
      notIncluded = 0,
      relative = 0;
  for (final r in rows) {
    notIncluded += r.counts[NutritionLineStatus.notIncluded] ?? 0;
    relative += r.relative;
    counted += r.counted;
    estimated += r.estimated;
    skipped += r.counts[NutritionLineStatus.skipped] ?? 0;
    noMatch += r.counts[NutritionLineStatus.noMatch] ?? 0;
    noAmount += r.counts[NutritionLineStatus.noAmount] ?? 0;
  }
  lines = counted + estimated + skipped + noMatch + noAmount + notIncluded;
  return {
    'recipes': rows.length,
    'scoredRecipes': scored.length,
    'medianShare': shares.isEmpty ? 0 : shares[shares.length ~/ 2],
    'pctAtLeast90': pct(scored.where((r) => r.share >= 0.9).length),
    'pctAtLeast90CountedOnly': pct(
      scored.where((r) => r.countedShare >= 0.9).length,
    ),
    'pctAtLeast80': pct(scored.where((r) => r.share >= 0.8).length),
    // Malin's 16 Dec rule: "Ingår inte" lines leave the denominator. The goal
    // is counted on newPctAtLeast90 (counted + estimated).
    'newPctAtLeast90': pct(scored.where((r) => r.newShare() >= 0.9).length),
    'newPctAtLeast90CountedOnly': pct(
      scored.where((r) => r.newShare(countedOnly: true) >= 0.9).length,
    ),
    'newPctAtLeast90Broad': pct(
      scored.where((r) => r.newShare(broad: true) >= 0.9).length,
    ),
    'excludedNarrow': rows.fold<int>(0, (a, r) => a + r.excludedNarrow),
    'excludedBroad': rows.fold<int>(0, (a, r) => a + r.excludedBroad),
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
    'notIncluded': notIncluded,
    'relative': relative,
    // The plan's cap: at most 10 % of the lines counted as a relative.
    'relativeShare': lines == 0 ? 0 : 100.0 * relative / lines,
    'optionalLines': rows.fold<int>(0, (a, r) => a + r.optionalLines),
    'skippedShare': lines == 0 ? 0 : 100.0 * skipped / lines,
    'estimatedShare': lines == 0 ? 0 : 100.0 * estimated / lines,
  };
}
