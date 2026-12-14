/// `NutritionSummary.isReliable`: the figure is shown only when enough of the
/// recipe is counted and nothing heavy is missing. Built from the real tables
/// so the boundary lines are real foods.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

late NutritionCalculator _calculator;

NutritionSummary _calc(List<String> lines) => _calculator.calculate(
  ingredients: [for (final l in lines) RecipeIngredient(name: '', raw: l)],
  portions: 4,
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

  // Counted lines of known weight, and unknown lines of a chosen weight.
  const counted = '100 g vetemjöl';
  const missingNoWeight = '1 drakfrukt';
  const missingSmall = '5 g drakfrukt';

  test('exactly 80 % counted with nothing heavy missing is reliable', () {
    final s = _calc([counted, counted, counted, counted, missingNoWeight]);
    expect(s.countedLines / s.countableLines, 0.8);
    expect(s.isReliable, isTrue);
  });

  test('79 % counted is not reliable', () {
    // 11 counted of 14 is 78.6 %.
    final s = _calc([
      for (var i = 0; i < 11; i++) counted,
      for (var i = 0; i < 3; i++) missingNoWeight,
    ]);
    expect(s.countedLines / s.countableLines, lessThan(0.8));
    expect(s.isReliable, isFalse);
  });

  test('a missing line as heavy as the counted weight stops the figure', () {
    final s = _calc([counted, counted, counted, counted, '500 g drakfrukt']);
    expect(s.isReliable, isFalse);
  });

  test('a missing line at exactly 15 % of the counted weight stops it', () {
    // Counted weight is 400 g; 15 % of that is 60 g.
    final s = _calc([counted, counted, counted, counted, '60 g drakfrukt']);
    expect(s.isReliable, isFalse);
  });

  test('a small missing line just under 15 % does not stop it', () {
    final s = _calc([counted, counted, counted, counted, '59 g drakfrukt']);
    expect(s.isReliable, isTrue);
  });

  test('a missing line with no stated weight is stopped only by the share', () {
    final s = _calc([counted, counted, counted, counted, missingNoWeight]);
    expect(s.isReliable, isTrue);
  });

  test('a light missing line is fine', () {
    final s = _calc([counted, counted, counted, counted, missingSmall]);
    expect(s.isReliable, isTrue);
  });

  test('a recipe of only skipped lines is not reliable', () {
    final s = _calc(['1 krm peppar', 'eventuellt 1 msk socker']);
    expect(s.countableLines, 0);
    expect(s.isReliable, isFalse);
  });

  test('an empty recipe is not reliable', () {
    expect(_calc(const []).isReliable, isFalse);
  });
}
