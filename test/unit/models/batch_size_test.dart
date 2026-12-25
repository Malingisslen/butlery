/// R-87: the amount of a recipe without portions, and how its "Ger" text
/// follows it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

void main() {
  test('the sizes run from half to four times', () {
    expect([for (final b in BatchSize.values) b.factor], [0.5, 1, 2, 3, 4]);
    expect(BatchSize.half.smaller, isNull);
    expect(BatchSize.four.larger, isNull);
    expect(BatchSize.one.larger, BatchSize.two);
    expect(BatchSize.one.smaller, BatchSize.half);
  });

  group('scaledYield', () {
    test('scales the leading number and keeps the rest', () {
      expect(scaledYield('20 bullar', 0.5), '10 bullar');
      expect(scaledYield('20 bullar', 1), '20 bullar');
      expect(scaledYield('20 bullar', 2), '40 bullar');
      expect(scaledYield('5 dl', 0.5), '2 ½ dl');
      expect(scaledYield('ca 2 dl', 2), 'ca 4 dl');
      expect(scaledYield('1 1/2 liter', 2), '3 liter');
    });

    test('scales both ends of a range', () {
      expect(scaledYield('10-12 bullar', 2), '20-24 bullar');
      expect(scaledYield('10 till 12 bullar', 0.5), '5 till 6 bullar');
    });

    test('makes one word plural only where the form is safe', () {
      expect(scaledYield('1 kaka', 2), '2 kakor');
      expect(scaledYield('1 kaka', 0.5), '½ kaka');
      expect(scaledYield('1 sats', 2), '2 sats');
      expect(scaledYield('1 stor kaka', 2), '2 stor kaka');
    });

    test('is null without a leading number', () {
      expect(scaledYield(null, 2), isNull);
      expect(scaledYield('en stor form', 2), isNull);
      expect(scaledYield('1 000 pepparkakor', 2), isNull);
    });

    test('is null for the size of a tin', () {
      expect(scaledYield('24 cm form', 2), isNull);
      expect(scaledYield('24cm form', 2), isNull);
      expect(scaledYield('24-cm form', 2), isNull);
      expect(scaledYield('ca 20-24 cm form', 2), isNull);
      expect(scaledYield('10 till 12 cm', 2), isNull);
      expect(scaledYield('20x30 cm', 2), isNull);
      expect(scaledYield('20 bullar à 5 cm', 2), '40 bullar à 5 cm');
      expect(scaledYield('1 form, 24 cm', 2), '2 form, 24 cm');
    });
  });

  test('a factor scales amounts and leaves a line without one', () {
    final lines = PortionScalerLogic.scaleEntriesByFactor(
      const [
        RecipeIngredient(raw: 'ca 2 dl mjölk', name: 'mjölk'),
        RecipeIngredient(raw: '2-3 dl vatten', name: 'vatten'),
        RecipeIngredient(raw: 'salt', name: 'salt'),
      ],
      0.5,
      false,
    );
    expect(lines[0], contains('1 dl'));
    expect(lines[1], '1-1 ½ dl vatten');
    expect(lines[2], 'salt');
  });
}
