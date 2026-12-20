/// A line whose unit the first matching row cannot weigh is weighed by a
/// later row for the same food, and gaps found in the open half of blind
/// facit 5 (general causes, not single recipes).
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

  String read(String raw) {
    final lines = calculator
        .calculate(
          ingredients: [RecipeIngredient(name: '', raw: raw)],
          portions: 4,
        )
        .lines;
    return [
      for (final l in lines) '${l.status.name} ${l.food?.name} ${l.grams}',
    ].join(' | ');
  }

  const cases = <String, String>{
    // The row for "farfalle" has no portion weight; the row for "pasta" has.
    '4 port pasta (t ex farfalle)': 'estimated Pasta okokt 300.0',
    // The row for "spaghetti" has no volume weight; "pasta" has.
    '1,5 dl pasta vermicelli (tunn spaghetti)': 'counted Pasta okokt 60.0',
    '4 port kokt ris': 'estimated Ris långkornigt kokt m. salt 640.0',
    '2 st naanbröd':
        'counted Bröd vitt vete vatten fibrer ca 3,5% typ pitabröd 180.0',
    '4 bitar baguette':
        'counted Bröd vitt vete fibrer ca 2,5% typ baguette 240.0',
    '8 st sardeller': 'counted Sardeller konserv. 32.0',
    // The parser drops "i", so the line reaches the table as "tonfisk olja".
    '2 burkar tonfisk olja': 'counted Tonfisk i olja konserv. avrunnen 280.0',
    '4 msk Zeta Pesto alla Genovese':
        'counted Pesto m. basilika pinjenötter cashewnötter 54.0',
    '650 g laxfilé med skinn': 'counted Lax odlad Norge fjordlax rå 650.0',
    '250 g fullkornsbröd': 'counted Bröd fullkorn vete råg fibrer ca 6% 250.0',
    // The flavour after the product is no food of its own ("chili").
    '200 g Arla Köket® Lätt crème fraiche paprika & chili':
        'counted Crème fraiche lätt fett 13% 200.0',
    '8 grillspett': 'skipped null null',
  };

  test('a can written into the name is the canned food, not the dry one', () {
    final line = calculator
        .calculate(
          ingredients: [
            RecipeIngredient(
              name: 'burk stora torkade vita bönor',
              amount: 400,
              unit: 'g',
              raw: '400 g burk stora torkade vita bönor',
            ),
          ],
          portions: 4,
        )
        .lines
        .single;
    expect(line.food?.name, startsWith('Stora vita bönor konserv.'));
  });

  cases.forEach((raw, expected) {
    test(raw, () => expect(read(raw), expected));
  });
}
