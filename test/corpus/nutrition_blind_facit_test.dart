/// Scores the nutrition calculator's kcal per portion against a blind,
/// hand-counted facit: the measurement of whether a SHOWN number is right,
/// which the corpus coverage measurement cannot give.
///
/// Script shaped as a test (the calculator and the import parser reach
/// Flutter code), tagged `corpus-tools` and skipped unless
/// `RUN_NUTRITION_BLIND=1`. Run it through `tools/nutrition_blind_facit_eval.dart`.
/// The recipes (web pages and cookbook text) and the facit stay outside the
/// repo for copyright reasons, so nothing here can run in CI.
@Tags(['corpus-tools'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';

bool get _shouldRun => Platform.environment['RUN_NUTRITION_BLIND'] == '1';

/// A shown number further off than this counts as a miss; one further off
/// than [_maxError] is the kind the target allows none of.
const _withinError = 0.15;
const _maxError = 0.30;

// A one-word line ending in a colon is a section heading on recipe sites
// ("Deg:"); the import keeps it out of the ingredient list.
final _heading = RegExp(r'^[^\d]{1,40}:$');

Map<String, dynamic> _lineJson(NutritionLine l) => {
  'name': l.name,
  'status': l.status.name,
  'grams': l.grams,
  'food': l.food?.name,
  'kcal': l.food == null || l.grams == null
      ? null
      : l.food!.per100g.kcal * l.grams! / 100,
  'relative': l.relative,
  'minor': l.minor,
  'optional': l.optional,
};

void main() {
  test(
    'blind facit: kcal per portion against hand-counted truth',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final env = Platform.environment;
      final dir = env['NUTRITION_BLIND_DIR']!;
      final recipes =
          (jsonDecode(File('$dir/recipes.json').readAsStringSync())
                  as Map<String, dynamic>)['recipes']
              as List<dynamic>;
      final facitFile = File('$dir/facit.json');
      final facit = facitFile.existsSync()
          ? (jsonDecode(facitFile.readAsStringSync())
                    as Map<String, dynamic>)['recipes']
                as Map<String, dynamic>
          : const <String, dynamic>{};
      final scope = env['NUTRITION_BLIND_SCOPE'] ?? 'open';

      final calculator = NutritionCalculator(
        table: NutritionTable.fromJsonStrings(
          foodsJson: File(
            'assets/data/livsmedel_naring.json',
          ).readAsStringSync(),
          matchingJson: File(
            'assets/data/naring_matchning.json',
          ).readAsStringSync(),
        ),
      );
      // The same parser a saved import goes through, so the calculator sees
      // the structured name/amount/unit the app stores, not only raw text.
      final parser = IngredientParsingStrategy();

      final rows = <Map<String, dynamic>>[];
      for (final r in recipes.cast<Map<String, dynamic>>()) {
        final sealed = r['sealed'] == true;
        if (scope == 'open' && sealed) continue;
        if (scope == 'sealed' && !sealed) continue;
        final lines = (r['lines'] as List<dynamic>)
            .cast<String>()
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && !_heading.hasMatch(l))
            .toList();
        final parsed = await parser.parseLines(lines);
        final ingredients = [
          for (final p in parsed.value ?? const [])
            RecipeIngredient.fromParsed(p),
        ];
        final summary = calculator.calculate(
          ingredients: ingredients,
          portions: r['portions'] as int?,
        );
        final id = r['id'] as String;
        final entry = facit[id] as Map<String, dynamic>?;
        final truth = entry?['kcal_per_portion'] as num?;
        final app = summary.perPortion?.kcal;
        rows.add({
          'id': id,
          'quota': r['quota'],
          'sealed': sealed,
          // A cookbook page whose lines the camera cut or doubled: the facit
          // counts the lines as written, and the score is also given without.
          'uncertain': entry?['osaker'] != null,
          'shown': summary.isReliable && app != null,
          'hiddenReason': summary.hiddenReason?.name,
          'appKcalPerPortion': app,
          'facitKcalPerPortion': truth,
          'error': app == null || truth == null || truth == 0
              ? null
              : (app - truth) / truth,
          'lines': [for (final l in summary.lines) _lineJson(l)],
        });
      }

      double abs(Map<String, dynamic> r) => (r['error'] as double).abs();
      Map<String, dynamic> score(Iterable<Map<String, dynamic>> set) {
        final scored = set.where((r) => r['error'] != null).toList();
        final shown = scored.where((r) => r['shown'] == true).toList();
        final within = shown.where((r) => abs(r) <= _withinError).length;
        return {
          'recipes': scored.length,
          'shown': shown.length,
          // Coverage needs no facit: every recipe in the set counts here.
          'allRecipes': set.length,
          'allShown': set.where((r) => r['shown'] == true).length,
          'shareWithin15': shown.isEmpty ? null : within / shown.length,
          'over15': [
            for (final r in shown)
              if (abs(r) > _withinError) r['id'],
          ],
          'over30': [
            for (final r in shown)
              if (abs(r) > _maxError) r['id'],
          ],
          'hidden': [
            for (final r in scored)
              if (r['shown'] != true) r['id'],
          ],
        };
      }

      final stats = {
        'scope': scope,
        'all': score(rows),
        'withoutUncertain': score(rows.where((r) => r['uncertain'] != true)),
        'web': score(rows.where((r) => '${r['id']}'.startsWith('web'))),
      };
      // ignore: avoid_print
      print(const JsonEncoder.withIndent('  ').convert(stats));
      final report = env['NUTRITION_BLIND_REPORT'];
      if (report != null) {
        File(report).writeAsStringSync(
          const JsonEncoder.withIndent(
            ' ',
          ).convert({'stats': stats, 'recipes': rows}),
        );
      }
    },
    skip: _shouldRun ? false : 'set RUN_NUTRITION_BLIND=1',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
