/// The nutrition reader and curated list against hand-written lines and
/// hand-counted recipes. A line the reader gets wrong, or a food that is
/// matched too loosely, turns this red; the cookbook corpus is measured
/// separately by `tools/corpus_nutrition_eval.dart`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

import '../../../fixtures/nutrition_line_facit.dart';

late NutritionCalculator _calculator;

NutritionSummary _calc(List<String> lines, {int? portions = 4}) =>
    _calculator.calculate(
      ingredients: [for (final l in lines) RecipeIngredient(name: '', raw: l)],
      portions: portions,
    );

void main() {
  setUpAll(() {
    _calculator = NutritionCalculator(
      table: NutritionTable.fromJsonStrings(
        foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
        matchingJson: File(
          'assets/data/naring_matchning.json',
        ).readAsStringSync(),
      ),
    );
  });

  test('the line facit covers every way a line can fail to count', () {
    expect(nutritionLineFacit.length, greaterThanOrEqualTo(35));
    expect(
      nutritionLineFacit.where(
        (c) => c.expected.any(
          (e) =>
              e.status == NutritionLineStatus.noMatch ||
              e.status == NutritionLineStatus.noAmount,
        ),
      ),
      isNotEmpty,
      reason: 'lines that must stay uncounted guard against loose matching',
    );
  });

  group('line facit', () {
    for (final c in nutritionLineFacit) {
      test(c.structured == null ? c.line : '${c.line} (strukturerad)', () {
        final s = c.structured;
        final lines = s == null
            ? _calc([c.line]).lines
            : _calculator
                  .calculate(
                    ingredients: [
                      RecipeIngredient(
                        name: s.name,
                        raw: c.line,
                        amount: s.amount,
                        unit: s.unit,
                      ),
                    ],
                    portions: 4,
                  )
                  .lines;
        expect(lines.length, c.expected.length);
        for (var i = 0; i < lines.length; i++) {
          final got = lines[i];
          final want = c.expected[i];
          expect(got.status, want.status, reason: 'line ${got.name}');
          expect(got.optional, want.optional);
          if (want.minor != null) expect(got.minor, want.minor);
          if (want.foodId != null) expect(got.food?.id, want.foodId);
          if (want.grams != null) {
            expect(got.grams, closeTo(want.grams!, 0.5));
          }
        }
      });
    }
  });

  group('hand-counted recipes', () {
    for (final r in nutritionRecipeFacit) {
      test('${r.title}: kcal per portion within 10 %', () {
        final summary = _calc(r.lines, portions: r.portions);
        expect(summary.perPortion, isNotNull);
        expect(
          summary.perPortion!.kcal,
          inInclusiveRange(r.kcalPerPortion * 0.9, r.kcalPerPortion * 1.1),
        );
      });
    }
  });
}
