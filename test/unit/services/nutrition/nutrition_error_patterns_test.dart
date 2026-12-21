/// The five error patterns Malin chose to fix once (21 Dec): cooked wine and
/// beer, peel on potatoes and root vegetables, coating flour, a weight stated
/// per piece, and sour cream. Grams and kcal are worked out by hand.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

void main() {
  late NutritionCalculator calculator;
  setUpAll(() {
    calculator = NutritionCalculator(
      table: NutritionTable.fromJsonStrings(
        foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
        matchingJson: File(
          'assets/data/naring_matchning.json',
        ).readAsStringSync(),
      ),
    );
  });

  NutritionLine only(String raw) => calculator
      .calculate(
        ingredients: [RecipeIngredient(name: '', raw: raw)],
        portions: 1,
      )
      .lines
      .single;

  double kcal(String raw) => calculator
      .calculate(
        ingredients: [RecipeIngredient(name: '', raw: raw)],
        portions: 1,
      )
      .total
      .kcal;

  group('a weight stated per piece', () {
    const shapes = [
      '4 skivor ryggbiff, à 150 g',
      '4 skivor ryggbiff, á 150 g',
      '4 skivor ryggbiff à 150 gram',
      '4 skivor ryggbiff, 150 g styck',
      '4 skivor ryggbiff, 150 g/st',
      '4 skivor ryggbiff (150 g styck)',
      '4 skivor ryggbiff, ca 150 g per skiva',
    ];
    for (final raw in shapes) {
      test('"$raw" is 600 g', () => expect(only(raw).grams, 600));
    }
    // The import hands over most lines already split into amount, unit and
    // name; the text then decides whether the line is read again.
    for (final tail in [
      'ryggbiff, à 150 g',
      'ryggbiff, á 150 g',
      'ryggbiff à 150 gram',
      'ryggbiff, 150 g styck',
      'ryggbiff, 150 g/st',
      'ryggbiff, ca 150 g per skiva',
    ]) {
      test('"4 skivor $tail" split by the import is 600 g', () {
        final line = calculator
            .calculate(
              ingredients: [
                RecipeIngredient(
                  name: tail,
                  raw: '4 skivor $tail',
                  amount: 4,
                  unit: 'skivor',
                ),
              ],
              portions: 1,
            )
            .lines
            .single;
        expect(line.grams, 600);
      });
    }
    test('without a stated weight the table weight stands', () {
      expect(only('4 skivor utskuren biff').grams, 360);
    });
  });

  group('wine and beer in a recipe', () {
    test('the alcohol is not counted', () {
      final wine = only('2 dl rött vin');
      expect(wine.food!.per100g.kcal, greaterThan(70));
      expect(kcal('2 dl rött vin'), lessThan(20));
      final beer = only('33 cl öl');
      final raw = beer.food!.per100g.kcal * beer.grams! / 100;
      expect(kcal('33 cl öl'), closeTo(raw - 3.5 * 0.789 * 7 * 3.3, 0.01));
    });
    test('other drinks are untouched', () {
      final milk = only('2 dl mjölk').food!;
      expect(milk.eaten.kcal, milk.per100g.kcal);
    });
  });

  group('peel', () {
    test('carrot and parsnip lose the peel', () {
      expect(only('500 g morötter').grams, closeTo(445, 0.01));
      expect(only('500 g palsternacka').grams, closeTo(425, 0.01));
    });
    test('peeled before weighing is left, peeled after is cut', () {
      expect(only('500 g skalade morötter').grams, 500);
      expect(only('500 g morötter, skalade').grams, closeTo(445, 0.01));
    });
    test('a potato weighed before peeling loses it', () {
      expect(only('1 kg potatis, skalad').grams, closeTo(810, 0.01));
    });
    test('a potato already peeled, or eaten with skin, does not', () {
      expect(only('1 kg skalad potatis').grams, 1000);
      expect(only('1 kg potatis').grams, 1000);
      expect(only('1 kg sparrispotatis').grams, 1000);
    });
  });

  group('coating flour', () {
    test('half of the flour for panering stays on the food', () {
      expect(only('1 dl vetemjöl till panering').grams, closeTo(30, 0.01));
    });
    test('crumbs for panering and "att vända i mjöl" count half too', () {
      expect(only('1 dl ströbröd till panering').grams, closeTo(22.5, 0.01));
      expect(only('1 dl vetemjöl att vända i').grams, closeTo(30, 0.01));
    });
    test('flour in a batter or dough is counted whole', () {
      expect(only('2 dl vetemjöl').grams, 120);
    });
  });

  group('sour cream', () {
    test('counts as the 30 % label, near crème fraîche 32 %', () {
      expect(only('2 dl syrad grädde').food!.name, contains('32'));
    });
  });
}
