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
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';

bool get _shouldRun => Platform.environment['RUN_NUTRITION_BLIND'] == '1';

/// A shown number further off than this counts as a miss; one further off
/// than [_maxError] is the kind the target allows none of.
const _withinError = 0.15;
const _maxError = 0.30;

final _colonHeading = RegExp(r'^[^\d]{1,40}:$');

/// The rows and their group headings as a link import stores them: a heading
/// the import knows ("Deg:", "Servering") becomes the section of the rows
/// under it and is no row of its own.
(List<String>, List<String?>) _splitHeadings(List<String> raw) {
  final lines = <String>[];
  final sections = <String?>[];
  String? current;
  for (final line in raw) {
    final role = LineRoles.of(line);
    switch (role.kind) {
      case LineRoleKind.blockMarker:
        current = null;
      case LineRoleKind.heading:
        current = role.label;
      case LineRoleKind.ingredient:
        lines.add(role.label!);
        sections.add(current);
      case LineRoleKind.undecided:
        lines.add(line);
        sections.add(current);
    }
  }
  return (lines, sections);
}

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
        final raw = (r['lines'] as List<dynamic>)
            .cast<String>()
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        // A cookbook page comes in through the text import, which knows
        // only a heading that ends in a colon.
        final (lines, sections) = r['quota'] == 'korpus'
            ? (
                raw.where((l) => !_colonHeading.hasMatch(l)).toList(),
                const <String?>[],
              )
            : _splitHeadings(raw);
        final parsed = await parser.parseLines(lines);
        final rowsParsed = parsed.value ?? const [];
        // Index-aligned, and dropped whole when the parser merged or lost a
        // line, as the import does.
        final aligned = sections.length == rowsParsed.length;
        final ingredients = [
          for (var i = 0; i < rowsParsed.length; i++)
            aligned
                ? RecipeIngredient.fromParsed(
                    rowsParsed[i],
                  ).copyWithSection(sections[i])
                : RecipeIngredient.fromParsed(rowsParsed[i]),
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
          'group':
              entry?['grupp'] ?? (entry?['osaker'] != null ? 'ocr' : 'vanlig'),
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

      // Counts per group only: the sealed half names no recipe, so it can be
      // run again without any fix learning which recipe missed.
      Map<String, dynamic> groupCounts(Iterable<Map<String, dynamic>> set) {
        final scored = set.where((r) => r['error'] != null).toList();
        final shown = scored.where((r) => r['shown'] == true).toList();
        return {
          'recipes': scored.length,
          'shown': shown.length,
          'within15': shown.where((r) => abs(r) <= _withinError).length,
          'over30': shown.where((r) => abs(r) > _maxError).length,
          'hidden': scored.length - shown.length,
        };
      }

      final groups = <String, dynamic>{
        for (final g in {for (final r in rows) '${r['group']}'})
          g: groupCounts(rows.where((r) => '${r['group']}' == g)),
      };
      if (scope != 'open') {
        const sealedStats = 'sealed or all: counts per group only';
        final onlyCounts = {
          'scope': scope,
          'note': sealedStats,
          'groups': groups,
        };
        // ignore: avoid_print
        print(const JsonEncoder.withIndent('  ').convert(onlyCounts));
        final sealedReport = env['NUTRITION_BLIND_REPORT'];
        if (sealedReport != null) {
          File(sealedReport).writeAsStringSync(
            const JsonEncoder.withIndent(' ').convert(onlyCounts),
          );
        }
        return;
      }

      final stats = {
        'scope': scope,
        'groups': groups,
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
