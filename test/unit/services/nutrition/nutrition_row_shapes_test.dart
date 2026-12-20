/// Row shapes that made the figure wrong or hidden on real recipes: several
/// ingredients on one line, a food to serve with, a name the table matched to
/// another food. Amounts are worked out by hand from the food table.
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

  NutritionSummary sum(List<RecipeIngredient> rows) =>
      calculator.calculate(ingredients: rows, portions: 4);
  RecipeIngredient row(String raw, {String? section}) =>
      RecipeIngredient(name: '', raw: raw, section: section);
  List<NutritionLine> read(String raw) => sum([row(raw)]).lines;

  group('several ingredients on one line, a dot between them', () {
    test('each food gets its own amount and a trailing amount is dropped', () {
      final summary = sum([
        row('350 g potatis • 250 g lök • 3 msk smör • 1½ l'),
      ]);
      expect(
        [for (final l in summary.lines) '${l.food?.name} ${l.grams}'],
        ['Potatis rå 350.0', 'Lök gul 250.0', 'Smör fett 80% 42.75'],
      );
      // 350 g × 79 + 250 g × 39 + 42.75 g × 766 kcal per 100 g.
      expect(summary.total.kcal, closeTo(701.465, 0.01));
    });

    test('a row the import already split into amount and name is split', () {
      for (final dot in ['•', '·']) {
        final lines = sum([
          RecipeIngredient(
            name: 'potatis $dot 250 g lök',
            raw: '350 g potatis $dot 250 g lök',
            amount: 350,
            unit: 'g',
          ),
        ]).lines;
        expect(
          [for (final l in lines) '${l.food?.name} ${l.grams}'],
          ['Potatis rå 350.0', 'Lök gul 250.0'],
          reason: dot,
        );
      }
    });

    test('a dash before an amount separates foods on such a line', () {
      final lines = read('köttbuljong • 1¼ dl gräddfil - 150 g ris');
      expect(
        [for (final l in lines) '${l.status.name} ${l.food?.name} ${l.grams}'],
        [
          'notIncluded Köttbuljong ätf. null',
          'counted Gräddfil fett 12% 125.0',
          'counted Ris långkornigt okokt 150.0',
        ],
      );
    });
  });

  group('a food to serve with, no amount given', () {
    test('"till servering" in the row lists it as a minor line', () {
      final line = read('surdegsbröd, till servering').single;
      expect(line.status, NutritionLineStatus.notIncluded);
      expect(line.minor, isTrue);
    });

    test('a row under the heading Servering is a minor line', () {
      final served = sum([row('surdegsbröd', section: 'Servering')]).lines;
      expect(served.single.status, NutritionLineStatus.notIncluded);
      expect(served.single.minor, isTrue);
      expect(read('surdegsbröd').single.minor, isFalse);
    });

    test('an unknown food under Till servering is a minor line', () {
      final line = sum([
        row('husets blandning', section: 'Till servering'),
      ]).lines.single;
      expect(line.food, isNull);
      expect(line.status, NutritionLineStatus.notIncluded);
      expect(line.minor, isTrue);
    });

    test('with an amount it is counted like any row', () {
      final line = read('2 skivor surdegsbröd till servering').single;
      expect(line.status, NutritionLineStatus.counted);
      expect(line.grams, 80);
    });

    test('rows to serve with do not hide the figure', () {
      List<RecipeIngredient> dish(String? section) => [
        row('400 g potatis'),
        row('2 dl gräddfil'),
        row('surdegsbröd', section: section),
        row('isbergssallad', section: section),
      ];
      expect(sum(dish('Servering')).tooMuchNotIncluded, isFalse);
      expect(sum(dish('Servering')).isReliable, isTrue);
      expect(sum(dish(null)).tooMuchNotIncluded, isTrue);
    });
  });

  group('the food a name means', () {
    test('the name before a comma wins over a word after it', () {
      final line = read('8 tortillabröd, majs').single;
      expect(line.food?.name, 'Bröd vitt vetetortilla');
      expect(line.grams, 320);
    });

    test('a describing word before the comma is not taken as the food', () {
      final line = read('500 g stor, mjölig potatis').single;
      expect(line.food?.name, 'Potatis rå');
      expect(line.grams, 500);
    });

    test('a food given as an example after the comma is the food', () {
      final line = read('350 g fiskfilé, t.ex. gös').single;
      expect(line.food?.name, 'Gös rå');
      expect(line.grams, 350);
    });

    test('a compound written apart is read as the compound', () {
      // Lemon juice is on the negligible list; "saft" alone is cordial.
      expect(
        read('1 msk citron saft').single.status,
        NutritionLineStatus.skipped,
      );
    });

    test('a cut named with its animal is that animal', () {
      for (final raw in [
        '400 g ytterfilé av ren',
        '400 g inner- eller ytterfilé av ren, som varit fryst i minst 2 dygn',
      ]) {
        final line = read(raw).single;
        expect(line.food?.name, 'Ren kött rå', reason: raw);
        expect(line.grams, 400, reason: raw);
      }
    });

    test('the word after a brand mark is tried when nothing else is known', () {
      final line = read('200 g Arla® Vitost krämig hel').single;
      expect(line.food?.name, 'Salladsost fett 22%');
      expect(line.grams, 200);
    });
  });

  group('amount shapes', () {
    test('"(à ca 150 g)" gives the weight of one package', () {
      final line = read('1 förp salladsmix (à ca 150 g)').single;
      expect(line.food?.name, 'Isbergssallat');
      expect(line.grams, 150);
    });

    test('"i olika färger" describes the food and is not its name', () {
      // As the import stores the row: the words after "i" taken as the name.
      final line = sum([
        const RecipeIngredient(
          name: 'olika färger',
          raw: '3 paprikor i olika färger',
          amount: 3,
        ),
      ]).lines.single;
      expect(line.food?.name, 'Paprika grön gul röd');
      expect(line.grams, 480);
    });

    test('one piece with its weight after a comma counts that weight', () {
      final line = read('1 bit rotselleri, ca 200 g').single;
      expect(line.status, NutritionLineStatus.counted);
      expect(line.food?.name, 'Rotselleri');
      expect(line.grams, 200);
    });

    test('the same row as the import stores it counts the same weight', () {
      final line = sum([
        const RecipeIngredient(
          name: 'rotselleri, ca 200 g',
          raw: '1 bit rotselleri, ca 200 g',
          amount: 1,
          unit: 'bit',
        ),
      ]).lines.single;
      expect(line.grams, 200);
    });

    test(
      'several pieces keep the table weight, the comma weight is unclear',
      () {
        final line = read('2 st rotselleri, ca 200 g').single;
        // Two pieces at the table's 500 g each; whether 200 g is per piece or
        // for both is not said.
        expect(line.grams, 1000);
      },
    );
  });

  group('a row that points to a part of the same recipe', () {
    RecipeIngredient inPart(String raw, String section) =>
        RecipeIngredient(name: '', raw: raw, section: section);

    test('is listed as left out and does not count the part twice', () {
      final lines = sum([
        inPart('4 dl avorioris', 'Risotto grundrecept'),
        inPart('4 portioner risotto (se grundrecept)', 'Arancini'),
      ]).lines;
      expect(lines.first.status, NutritionLineStatus.counted);
      expect(lines.last.status, NutritionLineStatus.notIncluded);
      expect(lines.last.minor, isTrue);
    });

    test('also finds the heading when the import kept it as a row', () {
      final lines = sum([
        row('Risotto grundrecept'),
        row('4 dl avorioris'),
        row('4 portioner risotto (se grundrecept)'),
      ]).lines;
      expect(lines.last.status, NutritionLineStatus.notIncluded);
    });

    test('is not its own heading', () {
      final lines = sum([row('smör (se grundrecept)')]).lines;
      expect(lines.single.status, isNot(NutritionLineStatus.notIncluded));
    });

    test('is not its own section either', () {
      final lines = sum([
        inPart('4 portioner risotto (se grundrecept)', 'Risotto grundrecept'),
      ]).lines;
      expect(lines.single.status, isNot(NutritionLineStatus.notIncluded));
    });

    test('needs the word the row refers to in the heading', () {
      final lines = sum([
        row('Smör'),
        row('1 portion smör (se sidan 5)'),
      ]).lines;
      expect(lines.last.status, isNot(NutritionLineStatus.notIncluded));
    });

    test('is not taken for one when the heading names another food', () {
      final lines = sum([
        inPart('4 dl avorioris', 'Annat grundrecept'),
        inPart('4 portioner pastasås (se grundrecept)', 'Sås'),
      ]).lines;
      expect(lines.last.status, isNot(NutritionLineStatus.notIncluded));
    });

    test('is not taken for one when no heading names the food', () {
      final lines = sum([
        inPart('4 dl avorioris', 'Risotto'),
        inPart('4 portioner pastasås (se grundrecept)', 'Sås'),
      ]).lines;
      expect(lines.last.status, isNot(NutritionLineStatus.notIncluded));
    });
  });

  group('a substitute written in brackets', () {
    test('is no second food and the row keeps its own amount', () {
      final line = sum([
        const RecipeIngredient(
          name: 'fast tofu (kan bytas ut mot valfritt vegokött eller tempeh)',
          raw:
              '400 g fast tofu (kan bytas ut mot valfritt vegokött eller tempeh)',
          amount: 400,
          unit: 'g',
        ),
      ]).lines.single;
      expect(line.status, NutritionLineStatus.counted);
      expect(line.food?.name, 'Tofu fast');
      expect(line.grams, 400);
    });
  });

  group('a heading the import did not know', () {
    test('a word above the row that names the same food is no gap', () {
      final lines = sum([row('Tofu'), row('400 g fast tofu')]).lines;
      expect(lines.first.status, NutritionLineStatus.notIncluded);
      expect(lines.first.minor, isTrue);
      expect(lines.last.grams, 400);
    });

    test('the word may end a compound food', () {
      final lines = sum([row('Spenat'), row('100 g babyspenat')]).lines;
      expect(lines.first.minor, isTrue);
      expect(lines.last.grams, 100);
    });

    test('a word inside another word is not the same food', () {
      final lines = sum([row('Ris'), row('400 g grisfärs')]).lines;
      expect(lines.first.minor, isFalse);
    });

    test('two rows with no amount are both gaps', () {
      final lines = sum([row('Tofu'), row('fast tofu i tärningar')]).lines;
      expect(lines.first.minor, isFalse);
    });

    test(
      'a row with no amount is still a gap when the next is another food',
      () {
        final lines = sum([row('Tofu'), row('2 dl mjölk')]).lines;
        expect(lines.first.minor, isFalse);
      },
    );
  });

  group('fat in a quantity to cook in', () {
    String status(String raw) => read(raw).first.status.name;

    test('a litre of oil or half a kilo of fat is poured away', () {
      expect(status('750 g kokosfett eller 1 l olja'), 'notIncluded');
      expect(status('1 l olja'), 'notIncluded');
      expect(status('7 dl rapsolja'), 'notIncluded');
    });

    test('the same recipe counts only the fat the potato takes up', () {
      final summary = sum([
        row('500 g mjölig potatis'),
        row('750 g kokosfett eller 1 l olja'),
      ]);
      expect(summary.soaksUpFat, isFalse);
      final fat = summary.lines.firstWhere((l) => l.relative);
      expect(fat.grams, closeTo(35, 0.01));
    });

    test('an ordinary amount of fat is counted', () {
      expect(status('50 g kokosfett'), 'counted');
      expect(status('2 dl olja'), 'counted');
      expect(status('0,5 l olja'), 'counted');
      expect(status('1/2 l olja'), 'counted');
      expect(status('500 g oljade tomater'), isNot('notIncluded'));
      expect(status('450 g smör'), 'counted');
    });
  });
}
