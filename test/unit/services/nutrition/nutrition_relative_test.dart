/// The nearest relative of a name the table does not know, against the real
/// bundled tables: a cut takes the food before it, any other last part only
/// counts inside the same dictionary group.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_relative.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

late NutritionTable _table;

/// The curated key a name is counted as, null when it has no relative.
String? _relativeOf(String name) =>
    NutritionRelative.find(_table, [NutritionKey.lookupKey(name)])?.key;

NutritionSummary _calc(
  String raw, {
  bool relatives = true,
  Map<String, int> choices = const {},
}) => NutritionCalculator(table: _table, householdChoices: choices).calculate(
  ingredients: [RecipeIngredient(name: '', raw: raw)],
  portions: 4,
  relatives: relatives,
);

void main() {
  setUpAll(() {
    _table = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
  });

  group('a cut takes the food before it', () {
    test('fish and game, with accents folded', () {
      expect(_relativeOf('gösfilé'), 'gös');
      expect(_relativeOf('torskfiléer'), 'torsk');
      expect(_relativeOf('hjortfärs'), 'hjort');
      expect(_relativeOf('rådjursstek'), 'rådjur');
    });

    test(
      'the name the calculator tests below use is not known as written',
      () {
        for (final name in ['comtekuber']) {
          expect(
            _table.curated(NutritionKey.lookupKey(name)),
            isNull,
            reason: name,
          );
          expect(_relativeOf(name), isNotNull, reason: name);
        }
      },
    );
  });

  group('another last part needs the same dictionary group', () {
    test('both parts poultry: the last part is the food', () {
      final last = NutritionKey.lookupKey('bröstfilé');
      expect(_table.group('kyckling'), _table.group(last));
      expect(_relativeOf('kycklingbröstfilé'), last);
    });

    test(
      'poultry and meat are different groups: "kycklingkött" is refused',
      () {
        // Premise: both parts are known, so only the group can refuse it.
        expect(_table.curated('kyckling'), isNotNull);
        expect(_table.curated('kött'), isNotNull);
        expect(_table.group('kyckling'), isNot(_table.group('kött')));
        expect(_relativeOf('kycklingkött'), isNull);
      },
    );

    test('a nut butter is not butter', () {
      expect(_table.curated('smör'), isNotNull);
      expect(_table.group('jordnöt'), isNot(_table.group('smör')));
      expect(_relativeOf('jordnötssmör'), isNull);
    });

    test('an unknown first part is refused: "matjesfiléer"', () {
      expect(_table.curated('matjes'), isNull);
      expect(_table.group('matjes'), isNull);
      expect(_relativeOf('matjesfiléer'), isNull);
    });
  });

  group('in the calculator', () {
    test('a relative is counted, marked, and counts as an estimate', () {
      final s = _calc('200 g comtekuber');
      final line = s.lines.single;
      expect(line.status, NutritionLineStatus.counted);
      expect(line.relative, isTrue);
      expect(line.food!.id, _table.curated('comte')!.foodId);
      expect(line.grams, closeTo(200, 1e-9));
      expect(s.estimatedLines, 1);
    });

    test('the cuts the name normaliser already strips are not relatives', () {
      // "hjortfärs" reaches its food through the normal name lookup, so the
      // estimate mark is kept for names that really needed a guess.
      final line = _calc('200 g hjortfärs', relatives: false).lines.single;
      expect(line.status, NutritionLineStatus.counted);
      expect(_calc('200 g hjortfärs').lines.single.relative, isFalse);
    });

    test('a known name is never marked as a relative', () {
      final line = _calc('200 g torsk').lines.single;
      expect(line.status, NutritionLineStatus.counted);
      expect(line.relative, isFalse);
    });

    test('with relatives off the same name is unmatched', () {
      final line = _calc('200 g comtekuber', relatives: false).lines.single;
      expect(line.status, NutritionLineStatus.noMatch);
      expect(line.food, isNull);
      expect(line.relative, isFalse);
    });

    test('a name with no relative is unmatched even with relatives on', () {
      final line = _calc('200 g matjesfiléer').lines.single;
      expect(line.status, NutritionLineStatus.noMatch);
    });

    test('the household\'s own pick beats a relative', () {
      final torsk = _table.curated('torsk')!.foodId;
      final key = NutritionKey.storageKey('comtekuber')!;
      // Premise: without the pick this name IS a relative of a different food.
      final plain = _calc('200 g comtekuber').lines.single;
      expect(plain.relative, isTrue);
      expect(plain.food!.id, isNot(torsk));

      final line = _calc(
        '200 g comtekuber',
        choices: {key: torsk},
      ).lines.single;
      expect(line.food!.id, torsk);
      expect(line.chosenByHousehold, isTrue);
      expect(line.relative, isFalse);
    });
  });
}
