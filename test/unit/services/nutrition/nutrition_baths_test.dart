/// Frying fat and pickling brine: the share of the bath the food takes with
/// it is counted as an estimate, where the recipe shape is clear, and the
/// figure stays hidden where it is not. Built from the real tables.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

late NutritionCalculator _calculator;

NutritionSummary _calc(List<String> lines) => _calculator.calculate(
  ingredients: [for (final l in lines) RecipeIngredient(name: '', raw: l)],
  portions: 4,
);

NutritionLine _line(NutritionSummary s, Pattern food) => s.lines.firstWhere(
  (l) => l.food?.name.toLowerCase().startsWith(food) ?? false,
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

  group('deep-frying fat', () {
    test('chips: 7 % of the potato weight is oil, shown as an estimate', () {
      final s = _calc(['1 kg potatis', '2 liter olja till fritering']);
      final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
      expect(oil.isCounted, isTrue);
      expect(oil.relative, isTrue);
      final potato = s.lines.firstWhere((l) => l.name.contains('potatis'));
      expect(oil.grams, closeTo(potato.grams! * 0.07, 0.01));
      expect(s.soaksUpFat, isFalse);
      expect(s.hiddenReason == NutritionHiddenReason.deepFried, isFalse);
    });

    test('breading, batter or dough takes up 10 %', () {
      final s = _calc([
        '600 g torsk',
        '100 g vetemjöl',
        '2 liter olja till fritering',
      ]);
      final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
      expect(oil.grams, closeTo(0.10 * 700, 0.5));
    });

    test('never more oil than the recipe states for the bath', () {
      final s = _calc(['1 kg potatis', '0,5 dl olja till fritering']);
      final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
      expect(oil.grams, closeTo(46, 0.5));
    });
    test('chips land within a tenth of Livsmedelsverket\'s analysed chips', () {
      // Pommes frites tillagad på restaurang: 352 kcal per 100 g, and about
      // 0.39 kg of chips from 1 kg raw potato (carbohydrate 43.4 against
      // 16.8 g per 100 g).
      final s = _calc(['1 kg potatis', '2 liter olja till fritering']);
      expect(s.total.kcal, closeTo(352 * 3.9, 352 * 3.9 * 0.10));
    });
  });

  group('pickling brine', () {
    test('only the food\'s share of the brine is counted', () {
      final s = _calc([
        '1000 g rödbetor',
        '1 dl ättiksprit 12%',
        '170 g strösocker',
        '4 dl vatten',
      ]);
      final sugar = _line(s, 'socker');
      final brine = s.lines
          .where((l) => l.edibleShare != null)
          .fold<double>(0, (a, l) => a + (l.grams! / l.edibleShare!));
      expect(sugar.edibleShare, closeTo(1000 / (1000 + brine), 0.001));
      expect(sugar.grams, closeTo(170 * sugar.edibleShare!, 0.5));
      expect(s.hasBrine, isFalse);
      expect(s.isReliable, isTrue);
    });

    test('wine vinegar and sugar in water is a brine too', () {
      final s = _calc([
        '2 rödlökar',
        '2 dl vitvinsvinäger',
        '100 g strösocker',
        '3 dl vatten',
      ]);
      expect(_line(s, 'socker').edibleShare, isNotNull);
      expect(_line(s, 'socker').grams, lessThan(100));
    });

    test('vinegar and sugar with no water is no brine here', () {
      final s = _calc(['2 äpplen', '1 dl vitvinsvinäger', '100 g strösocker']);
      expect(_line(s, 'socker').edibleShare, isNull);
      expect(_line(s, 'socker').grams, 100);
    });

    test(
      'pickled herring: the sugar lands where the analysed herring does',
      () {
        // Livsmedelsverket's Sill inlagd u. lag holds 17.7-19.3 g sugar per
        // 100 g herring; the classic 1-2-3 brine is 100 g vinegar, 170 g sugar
        // and 300 g water over 420 g herring.
        final s = _calc([
          '420 g sill',
          '100 g ättiksprit 12%',
          '170 g strösocker',
          '300 g vatten',
        ]);
        expect(_line(s, 'socker').grams! / 4.2, closeTo(18.5, 2));
      },
    );

    test('salt herring is the food, not a part of the brine', () {
      // The table has no curated salt herring; the household picks the food.
      final picked = NutritionCalculator(
        table: _calculator.table,
        householdChoices: {NutritionKey.storageKey('saltsill')!: 1273},
      );
      final s = picked.calculate(
        ingredients: [
          for (final l in [
            '400 g saltsill',
            '1 dl ättiksprit 12%',
            '170 g strösocker',
            '3 dl vatten',
            '1 rödlök',
          ])
            RecipeIngredient(name: '', raw: l),
        ],
        portions: 4,
      );
      expect(_line(s, 'saltsill').edibleShare, isNull);
      expect(_line(s, 'saltsill').grams, 400);
      expect(_line(s, 'socker').edibleShare, isNotNull);
    });

    test('a watermelon is no water', () {
      final s = _calc([
        '500 g vattenmelon',
        '2 rödlökar',
        '1 dl ättiksprit 12%',
        '2 dl socker',
      ]);
      expect(_line(s, 'vattenmelon').isCounted, isTrue);
      expect(_line(s, 'socker').edibleShare, isNull);
    });

    test('a spoon of vinegar with sugar and water is a sauce, not a brine', () {
      final s = _calc([
        '2 dl vatten',
        '1 msk ättiksprit 12%',
        '50 g socker',
        '300 g kyckling',
      ]);
      expect(_line(s, 'socker').edibleShare, isNull);
    });

    test('the allergen weigher is given no estimated bath', () {
      final s = _calculator.calculate(
        ingredients: [
          RecipeIngredient(name: '', raw: '1 kg potatis'),
          RecipeIngredient(name: '', raw: '2 liter olja till fritering'),
        ],
        portions: 4,
        readLines: false,
        relatives: false,
      );
      expect(s.soaksUpFat, isTrue);
    });

    test(
      'a sauce section with vinegar, sugar and water is left as written',
      () {
        final s = _calculator.calculate(
          ingredients: [
            RecipeIngredient(name: '', raw: '300 g kyckling'),
            RecipeIngredient(
              name: '',
              raw: '1 dl ättiksprit 12%',
              section: 'Sås',
            ),
            RecipeIngredient(name: '', raw: '100 g socker', section: 'Sås'),
            RecipeIngredient(name: '', raw: '3 dl vatten', section: 'Sås'),
            RecipeIngredient(name: '', raw: '1 msk majonnäs', section: 'Sås'),
          ],
          portions: 4,
        );
        expect(_line(s, 'socker').edibleShare, isNull);
      },
    );

    test('a serving section does not dilute the fried share', () {
      final s = _calculator.calculate(
        ingredients: [
          RecipeIngredient(name: '', raw: '600 g potatis'),
          RecipeIngredient(name: '', raw: '2 liter olja till fritering'),
          RecipeIngredient(
            name: '',
            raw: '2 kg gurka',
            section: 'Till servering:',
          ),
        ],
        portions: 4,
      );
      expect(s.isReliable, isTrue);
      expect(
        s.lines.firstWhere((l) => l.name.contains('olja')).isCounted,
        isTrue,
      );
    });
  });
}
