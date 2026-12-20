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

/// Each entry is `section|line`; no `|` means a line with no section.
NutritionSummary _calcS(List<String> entries) => _calculator.calculate(
  ingredients: [
    for (final e in entries)
      e.contains('|')
          ? RecipeIngredient(
              name: '',
              raw: e.substring(e.indexOf('|') + 1),
              section: e.substring(0, e.indexOf('|')),
            )
          : RecipeIngredient(name: '', raw: e),
  ],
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

    test('fried food lands within a fifth of Livsmedelsverket\'s analysis', () {
      // Per 100 g of the raw weight that goes in, as the cooked weight is not
      // stated: Kyckling nugget friterad 221 kcal, Fisk friterad 212 kcal.
      double per100(List<String> lines) {
        final s = _calc(lines);
        final raw = s.lines
            .where((l) => l.isCounted && !l.name.contains('olja'))
            .fold<double>(0, (a, l) => a + l.grams!);
        return s.total.kcal / raw * 100;
      }

      expect(
        per100([
          '600 g kycklingfilé',
          '100 g ströbröd',
          '1 ägg',
          '2 liter olja till fritering',
        ]),
        closeTo(221, 221 * 0.2),
      );
      expect(
        per100([
          '600 g torsk',
          '100 g vetemjöl',
          '2 dl öl',
          '2 liter olja till fritering',
        ]),
        closeTo(212, 212 * 0.2),
      );
    });

    test('only what goes into the fat takes it up, not the sauce beside', () {
      final s = _calcS([
        'Nuggets|600 g kycklingfilé',
        'Nuggets|100 g ströbröd',
        'Nuggets|2 liter olja till fritering',
        'Ärtkräm|300 g ärtor',
        'Ärtkräm|2 dl grädde',
      ]);
      final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
      expect(oil.isCounted, isTrue);
      expect(oil.grams, closeTo(0.10 * 700, 0.5));
    });

    test('a batter under its own heading goes with the fried food', () {
      final s = _calcS([
        'Fisk|600 g torsk',
        'Fisk|2 liter olja till fritering',
        'Smet|150 g vetemjöl',
        'Smet|2 dl öl',
        'Remoulad|3 dl majonnäs',
        'Remoulad|2 ägg',
      ]);
      final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
      final fried = s.lines
          .where((l) => l.food != null && !l.name.contains('olja'))
          .where((l) => l.name.contains('torsk') || l.name.contains('mjöl'))
          .fold<double>(0, (a, l) => a + l.grams!);
      expect(oil.grams, closeTo(0.10 * (fried + _line(s, 'öl').grams!), 1));
    });

    test(
      'a bath in a section of its own takes the foods but not the sauce',
      () {
        final s = _calcS([
          'Frityr|2 liter olja till fritering',
          'Fisk|600 g torsk',
          'Fisk|100 g ströbröd',
          'Sås|3 dl majonnäs',
        ]);
        final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
        expect(oil.isCounted, isTrue);
        expect(oil.grams, closeTo(0.10 * 700, 0.5));
      },
    );

    test(
      'a bath in its own section skips a sauce and counts a batter once',
      () {
        final s = _calcS([
          'Frityr|2 liter olja till fritering',
          'Fisk|600 g torsk',
          'Fisk|100 g ströbröd',
          'Ärtkräm|300 g ärtor',
          'Smet|150 g vetemjöl',
        ]);
        final oil = s.lines.firstWhere((l) => l.name.contains('olja'));
        expect(oil.grams, closeTo(0.10 * 850, 0.5));
      },
    );

    test('each bath takes only the food of its own section', () {
      final s = _calcS([
        'Fisk|600 g torsk',
        'Fisk|100 g ströbröd',
        'Fisk|1 liter olja till fritering',
        'Pommes|800 g potatis',
        'Pommes|2 liter olja till fritering',
      ]);
      final oils = s.lines.where((l) => l.name.contains('olja')).toList();
      expect(oils.length, 2);
      expect(
        oils.map((o) => o.grams!).toList()..sort(),
        [closeTo(56, 1), closeTo(70, 1)],
      );
    });
  });

  group('pickling brine', () {
    // The pickled food is a side in a dish: a section of its own beside a
    // main part that weighs more than it does.
    List<String> side(List<String> brine) => [
      'Kyckling|900 g kyckling',
      for (final l in brine) 'Inlagt|$l',
    ];

    test('a pickled side counts only the food\'s share of the brine', () {
      final s = _calcS(
        side([
          '300 g rödbetor',
          '1 dl ättiksprit 12%',
          '170 g strösocker',
          '4 dl vatten',
        ]),
      );
      final sugar = _line(s, 'socker');
      final brine = s.lines
          .where((l) => l.edibleShare != null)
          .fold<double>(0, (a, l) => a + (l.grams! / l.edibleShare!));
      expect(sugar.edibleShare, closeTo(300 / (300 + brine), 0.001));
      expect(sugar.grams, closeTo(170 * sugar.edibleShare!, 0.5));
      expect(s.hasBrine, isFalse);
      expect(s.isReliable, isTrue);
    });

    test('a pickle that is the whole recipe hides its figure', () {
      final s = _calc([
        '1000 g rödbetor',
        '1 dl ättiksprit 12%',
        '170 g strösocker',
        '4 dl vatten',
      ]);
      expect(s.hasBrine, isTrue);
      expect(s.isReliable, isFalse);
      expect(s.hiddenReason, NutritionHiddenReason.brine);
    });

    test('a brine is read from its ratios, not from 40 g of vinegar', () {
      final s = _calc([
        '500 g gurka',
        '30 g ättiksprit 12%',
        '100 g strösocker',
        '2 dl vatten',
      ]);
      expect(s.hasBrine, isTrue);
      expect(s.hiddenReason, NutritionHiddenReason.brine);
    });

    test('spices in the brine are not the pickled food', () {
      final s = _calcS(
        side([
          '200 g rödlök',
          '1 dl ättiksprit 12%',
          '100 g strösocker',
          '3 dl vatten',
          '30 g ingefära',
        ]),
      );
      final food = 200.0;
      final brineGrams = s.lines
          .where((l) => l.edibleShare != null && !l.name.contains('lök'))
          .fold<double>(0, (a, l) => a + (l.grams! / l.edibleShare!));
      expect(
        _line(s, 'socker').edibleShare,
        closeTo(food / (food + brineGrams), 0.001),
      );
      expect(_line(s, 'ingefära').edibleShare, isNotNull);
    });

    test('wine vinegar and sugar in water is a brine too', () {
      final s = _calcS(
        side([
          '2 rödlökar',
          '2 dl vitvinsvinäger',
          '100 g strösocker',
          '3 dl vatten',
        ]),
      );
      expect(_line(s, 'socker').edibleShare, isNotNull);
      expect(_line(s, 'socker').grams, lessThan(100));
    });

    test('a sweet-sour vegetable salad with little liquid is a brine', () {
      final s = _calc([
        '300 g gurka',
        '250 g tomater',
        '85 g strösocker',
        '50 ml vitvinsvinäger',
        '1 msk salt',
      ]);
      expect(s.hasBrine, isTrue);
      expect(s.hiddenReason, NutritionHiddenReason.brine);
    });

    test('a little vinegar beside a lot of food is no brine', () {
      final s = _calc([
        '1 kg äpplen',
        '1 dl vitvinsvinäger',
        '100 g strösocker',
      ]);
      expect(_line(s, 'socker').edibleShare, isNull);
      expect(_line(s, 'socker').grams, 100);
      expect(s.hasBrine, isFalse);
    });

    test(
      'pickled herring: the sugar lands where the analysed herring does',
      () {
        // Livsmedelsverket's Sill inlagd u. lag holds 17.7-19.3 g sugar per
        // 100 g herring; the classic 1-2-3 brine is 100 g vinegar, 170 g sugar
        // and 300 g water over 420 g herring.
        final s = _calcS([
          'Potatis|1000 g potatis',
          'Sill|420 g sill',
          'Sill|100 g ättiksprit 12%',
          'Sill|170 g strösocker',
          'Sill|300 g vatten',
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
          RecipeIngredient(name: '', raw: '1000 g potatis', section: 'Potatis'),
          for (final l in [
            '400 g saltsill',
            '1 dl ättiksprit 12%',
            '170 g strösocker',
            '3 dl vatten',
            '1 rödlök',
          ])
            RecipeIngredient(name: '', raw: l, section: 'Sill'),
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
      expect(s.hasBrine, isFalse);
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
