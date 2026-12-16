/// Lines the recipe gives no amount for are "not included": listed, never
/// counted and never missing, and only a large non-minor share of them makes
/// the figure unreliable.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

Map<String, dynamic> _food(int id, String name, {double kcal = 0}) => {
  'id': id,
  'name': name,
  'kcal': kcal,
};

final NutritionTable _table = NutritionTable.fromJsonStrings(
  foodsJson: jsonEncode({
    'version': 'test',
    'foods': [
      _food(1, 'Mjölk', kcal: 60),
      _food(11, 'Kycklingfilé', kcal: 100),
      _food(13, 'Salt'),
      _food(14, 'Koriander', kcal: 40),
    ],
  }),
  matchingJson: jsonEncode({
    'ingredients': {
      'mjölk': {'food': 1, 'gPerDl': 100},
      'kycklingfilé': {
        'food': 11,
        'units': {'st': 150},
      },
      'salt': {'food': 13, 'gPerDl': 120, 'toTaste': true},
      'koriander': {'food': 14, 'toTaste': true},
    },
    'negligible': ['peppar'],
  }),
);

RecipeIngredient _line(num? amount, String? unit, String name) =>
    RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: [if (amount != null) '$amount', ?unit, name].join(' '),
    );

NutritionSummary _calc(List<RecipeIngredient> lines) => NutritionCalculator(
  table: _table,
).calculate(ingredients: lines, portions: 4);

NutritionLine _counted() => const NutritionLine(
  name: 'Mjölk',
  storageKey: 'mjölk',
  status: NutritionLineStatus.counted,
  food: NutritionFood(id: 1, name: 'Mjölk', per100g: NutrientValues(kcal: 60)),
  grams: 100,
);

NutritionLine _out({bool minor = false}) => NutritionLine(
  name: 'Rad',
  storageKey: 'rad',
  status: NutritionLineStatus.notIncluded,
  minor: minor,
  text: 'Rad',
);

NutritionSummary _of(List<NutritionLine> lines) => NutritionSummary(
  total: NutrientValues.zero,
  basePortions: 4,
  lines: lines,
);

void main() {
  group('which lines are not included', () {
    test('a known food with no amount is, and a to-taste one is minor', () {
      final s = _calc([
        _line(null, null, 'kycklingfilé'),
        _line(null, null, 'koriander'),
      ]);
      expect(
        s.lines.map((l) => l.status),
        everyElement(NutritionLineStatus.notIncluded),
      );
      expect(s.lines[0].minor, isFalse);
      expect(s.lines[1].minor, isTrue);
      expect(s.lines[0].food!.id, 11);
      expect(s.missing, isEmpty);
      expect(s.countableLines, 0);
    });

    test('an unknown name with no amount is, never minor', () {
      final line = _calc([_line(null, null, 'drakfrukt')]).lines.single;
      expect(line.status, NutritionLineStatus.notIncluded);
      expect(line.minor, isFalse);
      expect(line.food, isNull);
    });

    test('the line keeps the text as the recipe wrote it', () {
      final line = _calc([
        RecipeIngredient(name: 'drakfrukt', raw: '  Drakfrukt, skuren '),
      ]).lines.single;
      expect(line.text, 'Drakfrukt, skuren');
    });

    test('a pinch is, whatever the unit spelling', () {
      for (final unit in NutritionCalculator.pinchUnits) {
        final line = _calc([_line(1, unit, 'kycklingfilé')]).lines.single;
        expect(line.status, NutritionLineStatus.notIncluded, reason: unit);
        expect(line.minor, isFalse, reason: unit);
      }
      expect(
        _calc([_line(1, 'Nypa', 'kycklingfilé')]).lines.single.status,
        NutritionLineStatus.notIncluded,
      );
      expect(_calc([_line(1, 'nypa', 'salt')]).lines.single.minor, isTrue);
    });

    test('a pinch of a name the table does not know is, never minor', () {
      expect(_table.curated('drakfrukt'), isNull);
      expect(_table.isNegligible('drakfrukt'), isFalse);
      for (final unit in NutritionCalculator.pinchUnits) {
        final line = _calc([_line(1, unit, 'drakfrukt')]).lines.single;
        expect(line.status, NutritionLineStatus.notIncluded, reason: unit);
        expect(line.minor, isFalse, reason: unit);
        expect(line.food, isNull, reason: unit);
      }
      expect(_calc([_line(1, 'nypa', 'drakfrukt')]).missing, isEmpty);
    });

    test('an unknown name with an amount that is no pinch stays noMatch', () {
      final s = _calc([_line(2, 'dl', 'drakfrukt')]);
      expect(s.lines.single.status, NutritionLineStatus.noMatch);
      expect(s.missing, hasLength(1));
    });

    test('a splash stays noAmount, since the household may fill it in', () {
      expect(NutritionCalculator.pinchUnits, isNot(contains('skvätt')));
      expect(NutritionCalculator.pinchUnits, isNot(contains('stänk')));
      for (final unit in ['skvätt', 'stänk']) {
        final s = _calc([_line(1, unit, 'kycklingfilé')]);
        expect(
          s.lines.single.status,
          NutritionLineStatus.noAmount,
          reason: unit,
        );
        expect(s.missing, hasLength(1));
      }
    });

    test(
      'a pinch is not a missing line, so it never makes a figure unreliable',
      () {
        final s = _calc([
          _line(100, 'g', 'mjölk'),
          _line(1, 'nypa', 'kycklingfilé'),
        ]);
        expect(s.lines[1].status, NutritionLineStatus.notIncluded);
        expect(s.missing, isEmpty);
        expect(s.countableLines, 1);
      },
    );
  });

  group('optional lines', () {
    late NutritionCalculator calculator;
    setUpAll(() {
      calculator = NutritionCalculator(
        table: NutritionTable.fromJsonStrings(
          foodsJson: File(
            'assets/data/livsmedel_naring.json',
          ).readAsStringSync(),
          matchingJson: File(
            'assets/data/naring_matchning.json',
          ).readAsStringSync(),
        ),
      );
    });

    NutritionLine read(String raw) => calculator
        .calculate(
          ingredients: [RecipeIngredient(name: '', raw: raw)],
          portions: 4,
        )
        .lines
        .single;

    test('a garnish with no amount is listed, minor', () {
      final line = read('persilja till garnering');
      expect(line.optional, isTrue);
      expect(line.status, NutritionLineStatus.notIncluded);
      expect(line.minor, isTrue);
      expect(line.text, 'persilja till garnering');
    });

    test('an optional line with an amount is left out silently', () {
      for (final raw in ['1 msk smör till pensling', 'ev. 1 msk socker']) {
        final line = read(raw);
        expect(line.optional, isTrue, reason: raw);
        expect(line.status, NutritionLineStatus.skipped, reason: raw);
      }
    });

    test('an alternative or a parenthesised line is left out silently', () {
      for (final raw in ['eller 100 g skalade räkor', '(riven ost)']) {
        final line = read(raw);
        expect(line.optional, isTrue, reason: raw);
        expect(line.status, NutritionLineStatus.skipped, reason: raw);
      }
    });
  });

  group('an optional garnish of a negligible food', () {
    test('stays skipped, not listed', () {
      expect(_table.isNegligible('peppar'), isTrue);
      expect(_table.curated('peppar'), isNull);
      final line = _calc([
        RecipeIngredient(name: '', raw: 'peppar till garnering'),
      ]).lines.single;
      expect(line.optional, isTrue);
      expect(line.status, NutritionLineStatus.skipped);
      expect(line.minor, isFalse);
    });

    test('while a curated food in the same shape is listed', () {
      final line = _calc([
        RecipeIngredient(name: '', raw: 'koriander till garnering'),
      ]).lines.single;
      expect(line.status, NutritionLineStatus.notIncluded);
      expect(line.minor, isTrue);
    });
  });

  group('the guard against too many lines with no amount', () {
    test(
      'exactly a third of the countable lines left out is still reliable',
      () {
        final s = _of([_counted(), _counted(), _out()]);
        expect(s.countableLines, 2);
        expect(s.notIncluded, hasLength(1));
        expect(s.tooMuchNotIncluded, isFalse);
        expect(s.isReliable, isTrue);
      },
    );

    test('one more than a third is not', () {
      final s = _of([_counted(), _out()]);
      expect(s.tooMuchNotIncluded, isTrue);
      expect(s.isReliable, isFalse);
      // The same recipe without that line is fine, so the line is the cause.
      expect(_of([_counted()]).isReliable, isTrue);
    });

    test('two out of six is a third, three out of seven is more', () {
      expect(
        _of([
          for (var i = 0; i < 4; i++) _counted(),
          _out(),
          _out(),
        ]).isReliable,
        isTrue,
      );
      expect(
        _of([
          for (var i = 0; i < 4; i++) _counted(),
          _out(),
          _out(),
          _out(),
        ]).tooMuchNotIncluded,
        isTrue,
      );
    });

    test('salt and herbs (minor) never count against it', () {
      final s = _of([_counted(), _out(minor: true), _out(minor: true)]);
      expect(s.notIncluded, hasLength(2));
      expect(s.tooMuchNotIncluded, isFalse);
      expect(s.isReliable, isTrue);
    });

    test('a recipe of nothing but lines with no amount is unreliable', () {
      final s = _of([_out(), _out()]);
      expect(s.countableLines, 0);
      expect(s.tooMuchNotIncluded, isTrue);
      expect(s.isReliable, isFalse);
    });

    test('a recipe of only minor lines has nothing to count and no figure', () {
      final s = _of([_out(minor: true)]);
      expect(s.tooMuchNotIncluded, isFalse);
      expect(s.countableLines, 0);
      expect(s.isReliable, isFalse);
    });

    test(
      'through the calculator: salt, herb and one counted line is reliable',
      () {
        final s = _calc([
          _line(null, null, 'salt'),
          _line(null, null, 'koriander'),
          _line(100, 'g', 'mjölk'),
        ]);
        expect(s.notIncluded.every((l) => l.minor), isTrue);
        expect(s.notIncluded, hasLength(2));
        expect(s.isReliable, isTrue);
      },
    );

    test('through the calculator: a non-minor line with no amount tips it', () {
      final s = _calc([
        _line(100, 'g', 'mjölk'),
        _line(null, null, 'kycklingfilé'),
      ]);
      expect(s.tooMuchNotIncluded, isTrue);
      expect(s.isReliable, isFalse);
    });
  });

  group('estimated lines', () {
    test('a counted line that is a nearest relative is an estimate too', () {
      const relative = NutritionLine(
        name: 'Gösfilé',
        storageKey: 'gösfilé',
        status: NutritionLineStatus.counted,
        food: NutritionFood(
          id: 2,
          name: 'Gös',
          per100g: NutrientValues(kcal: 90),
        ),
        grams: 200,
        relative: true,
      );
      final s = _of([_counted(), relative]);
      expect(s.countedLines, 2);
      expect(s.estimatedLines, 1);
    });

    test('a relative that is not counted is not an estimate', () {
      final s = _of([
        _counted(),
        const NutritionLine(
          name: 'Gösfilé',
          storageKey: 'gösfilé',
          status: NutritionLineStatus.noAmount,
          relative: true,
        ),
      ]);
      expect(s.estimatedLines, 0);
    });
  });
}
