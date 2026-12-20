/// The user's portion size (Liten, Vanlig, Stor; Malin 2026-12-20) scales
/// only the standard serving guessed for a line without a weight, and the
/// line stays an estimate from the usual amount.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

late NutritionTable _table;

RecipeIngredient _ing(num? amount, String? unit, String name) =>
    RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: [if (amount != null) '$amount', ?unit, name].join(' '),
    );

NutritionLine _line(
  RecipeIngredient ingredient,
  PortionSize size, {
  Map<String, NutritionAmountChoice> amounts = const {},
  String? recipeId,
}) =>
    NutritionCalculator(
          table: _table,
          amountChoices: amounts,
          portionSize: size,
        )
        .calculate(ingredients: [ingredient], portions: 4, recipeId: recipeId)
        .lines
        .single;

void main() {
  setUpAll(() {
    _table = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
  });

  test('the factors are Liten 0.75, Vanlig 1.0, Stor 1.3', () {
    expect(PortionSize.small.factor, 0.75);
    expect(PortionSize.normal.factor, 1.0);
    expect(PortionSize.large.factor, 1.3);
  });

  test('a "4 port" line grows from Liten to Vanlig to Stor and stays an '
      'estimate from the usual amount', () {
    final pasta = _ing(4, 'port', 'pasta');
    final small = _line(pasta, PortionSize.small);
    final normal = _line(pasta, PortionSize.normal);
    final large = _line(pasta, PortionSize.large);

    // Premise: Vanlig is the table's serving, 75 g of pasta per portion.
    expect(normal.grams, 300);
    expect(small.grams, closeTo(300 * 0.75, 1e-9));
    expect(large.grams, closeTo(300 * 1.3, 1e-9));
    expect(small.grams! < normal.grams! && normal.grams! < large.grams!, true);
    for (final line in [small, normal, large]) {
      expect(line.status, NutritionLineStatus.estimated);
      expect(line.amountSource, NutritionAmountSource.usual);
      expect(line.portionSized, isTrue);
      expect(line.amount, line.grams, reason: 'shown in grams');
    }
  });

  test('bread with no amount (usual "4 st") follows the portion size', () {
    final bread = _ing(null, null, 'bröd');
    final small = _line(bread, PortionSize.small);
    final normal = _line(bread, PortionSize.normal);
    final large = _line(bread, PortionSize.large);
    expect(normal.grams, 4 * 35);
    expect(small.grams, closeTo(4 * 35 * 0.75, 1e-9));
    expect(large.grams, closeTo(4 * 35 * 1.3, 1e-9));
    expect(large.amount, closeTo(4 * 1.3, 1e-9));
    for (final line in [small, normal, large]) {
      expect(line.status, NutritionLineStatus.estimated);
      expect(line.amountSource, NutritionAmountSource.usual);
      expect(line.portionSized, isTrue);
    }
  });

  test('seasoning and frying fat (usual amount in spoons) do not change', () {
    for (final name in ['salt', 'smör']) {
      final normal = _line(_ing(null, null, name), PortionSize.normal);
      final large = _line(_ing(null, null, name), PortionSize.large);
      final small = _line(_ing(null, null, name), PortionSize.small);
      expect(normal.status, NutritionLineStatus.estimated, reason: name);
      expect(large.grams, normal.grams, reason: name);
      expect(small.grams, normal.grams, reason: name);
      expect(large.portionSized, isFalse, reason: name);
    }
  });

  test('an amount the household entered is never scaled', () {
    const choice = NutritionAmountChoice(amount: 300, unit: 'g');
    final everyRecipe = _line(
      _ing(4, 'port', 'bulgur'),
      PortionSize.large,
      amounts: {'bulgur': choice},
    );
    expect(everyRecipe.amountSource, NutritionAmountSource.household);
    expect(everyRecipe.grams, 300);
    expect(everyRecipe.portionSized, isFalse);

    final thisRecipe = _line(
      _ing(null, null, 'bröd'),
      PortionSize.small,
      amounts: {
        NutritionAmountChoice.recipeKey(
          'r1',
          NutritionKey.storageKey('bröd')!,
        )!: choice,
      },
      recipeId: 'r1',
    );
    expect(thisRecipe.amountSource, NutritionAmountSource.thisRecipe);
    expect(thisRecipe.grams, 300);
    expect(thisRecipe.portionSized, isFalse);
  });

  test('a weight the recipe gives is never scaled', () {
    final normal = _line(_ing(250, 'g', 'pasta'), PortionSize.normal);
    final large = _line(_ing(250, 'g', 'pasta'), PortionSize.large);
    expect(normal.status, NutritionLineStatus.counted);
    expect(large.grams, 250);
    expect(large.portionSized, isFalse);
  });

  test('the summary knows when a line follows the portion size', () {
    NutritionSummary of(List<RecipeIngredient> ingredients) =>
        NutritionCalculator(
          table: _table,
        ).calculate(ingredients: ingredients, portions: 4);
    expect(of([_ing(4, 'port', 'pasta')]).hasPortionSizedLines, isTrue);
    expect(
      of([
        _ing(250, 'g', 'pasta'),
        _ing(null, null, 'salt'),
      ]).hasPortionSizedLines,
      isFalse,
    );
  });

  test('a missing or unknown stored value reads as Vanlig', () {
    expect(PortionSize.parse(null), PortionSize.normal);
    expect(PortionSize.parse('huge'), PortionSize.normal);
    expect(PortionSize.parse(3), PortionSize.normal);
    for (final size in PortionSize.values) {
      expect(PortionSize.parse(size.storageValue), size);
    }
  });
}
