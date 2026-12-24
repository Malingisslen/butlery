/// `NutritionSummary.isReliable`: the figure is shown only when enough of the
/// recipe is counted and nothing heavy is missing. Built from the real tables
/// so the boundary lines are real foods.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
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
  const missingSmallUnit = '1 tsk drakfrukt';

  test('exactly 80 % counted with nothing heavy missing is reliable', () {
    final s = _calc([counted, counted, counted, counted, missingSmallUnit]);
    expect(s.countedLines / s.countableLines, 0.8);
    expect(s.isReliable, isTrue);
  });

  test('79 % counted is not reliable', () {
    // 11 counted of 14 is 78.6 %.
    final s = _calc([
      for (var i = 0; i < 11; i++) counted,
      for (var i = 0; i < 3; i++) missingSmallUnit,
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

  // Malin 16 Dec: a missing food that can weigh heavily hides the figure,
  // whatever share of the lines is counted.
  group('a missing line with no weight', () {
    test('in pieces, decilitres or packs stops the figure', () {
      for (final heavy in [
        missingNoWeight,
        '4 dl drakfruktspasta',
        '1 paket drakfrukt',
        '2 burkar drakfrukt',
      ]) {
        final s = _calc([counted, counted, counted, counted, counted, heavy]);
        expect(s.countedLines / s.countableLines, greaterThan(0.8));
        expect(s.isReliable, isFalse, reason: heavy);
      }
    });

    test('in a small unit, up to one tablespoon, is light', () {
      for (final light in [
        missingSmallUnit,
        '1 krm drakfrukt',
        '1 msk drakfrukt',
        '2 kvistar drakfrukt',
      ]) {
        final s = _calc([counted, counted, counted, counted, counted, light]);
        expect(s.isReliable, isTrue, reason: light);
      }
    });

    test('two tablespoons is no longer small', () {
      final s = _calc([
        counted,
        counted,
        counted,
        counted,
        counted,
        '2 msk drakfrukt',
      ]);
      expect(s.isReliable, isFalse);
    });

    test('a spice the table knows but cannot weigh is light', () {
      final s = _calc([
        counted,
        counted,
        counted,
        counted,
        counted,
        '1 påse cumin',
      ]);
      final line = s.missing.single;
      expect(line.minor, isTrue, reason: 'cumin is a to-taste food');
      expect(s.isReliable, isTrue);
    });
  });

  test('a figure above the kcal ceiling per portion is not shown', () {
    // 1 kg butter for one portion is about 7 400 kcal: a misread, not a dish.
    final heavy = _calculator.calculate(
      ingredients: [RecipeIngredient(name: '', raw: '1000 g smör')],
      portions: 1,
    );
    expect(heavy.perPortion!.kcal, greaterThan(1600));
    expect(heavy.isReliable, isFalse);
    final fine = _calculator.calculate(
      ingredients: [RecipeIngredient(name: '', raw: '1000 g smör')],
      portions: 8,
    );
    expect(fine.isReliable, isTrue);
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

  group('a figure the recipe cannot give is hidden with its reason', () {
    test('deep-fried but not the main of the dish: fat soaked up unknown', () {
      final s = _calc([
        '500 g pasta',
        '100 g kapris',
        '2 liter olja till fritering',
      ]);
      expect(s.soaksUpFat, isTrue);
      expect(s.isReliable, isFalse);
      expect(s.hiddenReason, NutritionHiddenReason.deepFried);
    });

    test('frying in a pan is counted, not hidden', () {
      final s = _calc([counted, counted, '2 msk olja till stekning']);
      expect(s.soaksUpFat, isFalse);
      expect(s.isReliable, isTrue);
      expect(s.hiddenReason, isNull);
    });

    test('a brine with no water to weigh it by hides the figure', () {
      final s = _calc(['1 dl ättiksprit 12%', '2 dl strösocker', '2 rödlökar']);
      expect(s.hasBrine, isTrue);
      expect(s.hiddenReason, NutritionHiddenReason.brine);
    });

    test('a fried product without an amount is not frying fat', () {
      final s = _calc([counted, counted, counted, counted, 'friterad lök']);
      expect(s.soaksUpFat, isFalse);
    });

    NutritionSummary withFood(String food) => NutritionSummary(
      total: const NutrientValues(kcal: 100),
      basePortions: 4,
      lines: [
        NutritionLine(
          name: food,
          storageKey: 'x',
          food: NutritionFood(
            id: 1,
            name: food,
            per100g: const NutrientValues(kcal: 20),
          ),
          grams: 200,
          status: NutritionLineStatus.counted,
        ),
      ],
    );

    test('radish is no vinegar, a vinegar of the same weight is', () {
      expect(withFood('Rättika').hasBrine, isFalse);
      expect(withFood('Ättiksprit 12%').hasBrine, isTrue);
    });

    test('acetic acid and pickled gherkins are no brine', () {
      expect(withFood('Vinäger ättiksyra 7%').hasBrine, isFalse);
      expect(withFood('Ättiksgurka u. lag').hasBrine, isFalse);
    });

    test('wine vinegar in a sauce is shown, not hidden as a brine', () {
      final s = _calc(['5 msk vitvinsvinäger', '600 g fläskfilé']);
      expect(s.isReliable, isTrue);
      expect(s.hiddenReason, isNull);
    });

    test('a spoon of vinegar for taste is no brine', () {
      final s = _calc([counted, counted, '1 msk ättiksprit 12%']);
      expect(s.hasBrine, isFalse);
      expect(s.isReliable, isTrue);
    });

    test('a figure over the ceiling says it is implausible', () {
      final s = _calculator.calculate(
        ingredients: [RecipeIngredient(name: '', raw: '1000 g smör')],
        portions: 1,
      );
      expect(s.hiddenReason, NutritionHiddenReason.implausible);
    });

    test('a very light dish with every line counted is shown', () {
      final s = _calc([
        '100 g gurka',
        '100 g gurka',
        '100 g gurka',
        '100 g gurka',
      ]);
      expect(s.perPortion!.kcal, lessThan(40));
      expect(s.isReliable, isTrue);
    });

    test('a very light dish with a left-out line is hidden as missing', () {
      final s = _calc([
        '100 g gurka',
        '100 g gurka',
        '100 g gurka',
        '100 g gurka',
        missingSmallUnit,
      ]);
      expect(s.perPortion!.kcal, lessThan(40));
      expect(s.isReliable, isFalse);
      expect(s.hiddenReason, NutritionHiddenReason.missing);
    });

    test('too much missing asks the user to fill in', () {
      final s = _calc([counted, '500 g drakfrukt']);
      expect(s.hiddenReason, NutritionHiddenReason.missing);
    });
  });

  group('the line\'s state picks the table row', () {
    NutritionLine line(String raw) => _calc([raw]).lines.single;

    test('a state after the food still finds the cooked row', () {
      expect(
        line('4 fast potatis, kokta med skal').food?.name,
        'Potatis kokt u. salt',
      );
    });

    test('boiled eggs are the boiled food', () {
      expect(line('4 ägg, kokta').food?.name, 'Ägg kokt');
    });

    test('dried basil stays negligible though fresh basil has a row', () {
      expect(line('1 tsk torkad basilika').status, NutritionLineStatus.skipped);
    });

    test('parboiled rice is the dry rice', () {
      expect(line('3 dl förkokt ris').food?.name, contains('okokt'));
    });

    test('a whole chicken counts its meat and is marked estimated', () {
      final chicken = line('1 hel kyckling');
      expect(chicken.edibleShare, 0.68);
      expect(chicken.grams, closeTo(1300 * 0.68, 1e-9));
      expect(chicken.isEstimatedFood, isTrue);
    });

    test('a whole fish by weight loses its bones, by piece it does not', () {
      expect(line('1 kg hel torsk').edibleShare, 0.55);
      expect(line('2 hela torskar').edibleShare, isNull);
    });

    test('five garlic cloves are cloves, not heads', () {
      expect(line('5 st vitlöksklyftor').grams, closeTo(25, 1e-9));
    });

    test('one part\'s bones do not reach the other part of a split line', () {
      final lines = _calc(['1 hel kyckling, 5 dl buljong']).lines;
      final broth = lines.firstWhere((l) => l.name.contains('buljong'));
      expect(broth.edibleShare, isNull);
    });

    test('salt for the cooking water does not take the pasta with it', () {
      final lines = _calc(['400 g pasta + 2 msk salt till kokvattnet']).lines;
      final pasta = lines.firstWhere((l) => l.name.contains('pasta'));
      expect(pasta.isCounted, isTrue);
      expect(pasta.grams, closeTo(400, 1e-9));
    });

    test('large pieces weigh more than the table\'s piece', () {
      final plain = line('4 potatisar').grams!;
      expect(line('4 stora potatisar').grams, closeTo(plain * 1.5, 1e-9));
    });
  });

  group('amounts the recipe gives in packs, portions and cubes', () {
    NutritionLine line(String raw) => _calc([raw]).lines.single;

    test('a pack of a food sold canned is the can, drained weight', () {
      final l = line('2 förp kikärtor');
      expect(l.food?.name, 'Kikärtor konserv. u. lag');
      expect(l.grams, closeTo(480, 1e-9));
    });

    test('a pack of a food with no canned row keeps its own weight', () {
      final l = line('1 förp matlagningsgrädde');
      expect(l.food?.name, 'Matlagningsgrädde fett 15%');
      expect(l.grams, closeTo(200, 1e-9));
    });

    test('portions of rice and mash weigh the table\'s portion', () {
      expect(line('4 port ris').grams, closeTo(260, 1e-9));
      final mash = line('2 portioner potatismos');
      expect(mash.food?.name, 'Potatismos hemlagad');
      expect(mash.grams, closeTo(400, 1e-9));
    });

    test('a flavoured bouillon cube is a cube, also in decomposed Unicode', () {
      for (final raw in [
        '1 svampbuljongtärningar',
        '1 svampbuljongta\u0308rningar',
      ]) {
        final l = line(raw);
        expect(l.food?.name, 'Köttbuljong pulver tärning', reason: raw);
        expect(l.grams, closeTo(10, 1e-9), reason: raw);
      }
    });
  });

  test('an estimated line counts as a counted line', () {
    const flour = NutritionFood(
      id: 1,
      name: 'Vetemjöl',
      per100g: NutrientValues(kcal: 340),
    );
    final summary = NutritionSummary(
      total: const NutrientValues(kcal: 800),
      basePortions: 4,
      lines: [
        for (final name in ['mjöl', 'socker'])
          NutritionLine(
            name: name,
            storageKey: name,
            food: flour,
            grams: 100,
            status: NutritionLineStatus.estimated,
          ),
      ],
    );

    expect(summary.countedLines, 2);
    expect(summary.estimatedLines, 2);
    expect(summary.isReliable, isTrue);
  });
}
