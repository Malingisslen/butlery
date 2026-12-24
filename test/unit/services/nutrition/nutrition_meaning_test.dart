// N-60: a food the household has said what it is counts as that food in the
// nutrition values, unless the household or the table already has one.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_meaning.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';

import '../../../infrastructure/helpers/fake_household_meanings.dart';

Map<String, Object> _food(int id, String name, num kcal) => {
  'id': id,
  'name': name,
  'kcal': kcal,
  'kj': kcal * 4.184,
  'fat': 0,
  'satFat': 0,
  'carbs': 0,
  'sugar': 0,
  'fiber': 0,
  'protein': 0,
  'salt': 0,
};

final _table = NutritionTable.fromJsonStrings(
  foodsJson: jsonEncode({
    'version': 'test',
    'foods': [_food(1, 'Sojasås', 60), _food(2, 'Majonnäs', 700)],
  }),
  matchingJson: jsonEncode({
    'ingredients': {
      'sojasås': {
        'food': 1,
        'gPerDl': 100,
      },
    },
  }),
);

const _entry = RecipeIngredient(
  amount: 2,
  unit: 'msk',
  name: 'sambal badjak',
  raw: '2 msk sambal badjak',
);

NutritionLine _count({
  RecipeIngredient entry = _entry,
  Map<String, IngredientData> meanings = const {},
  Map<String, int> choices = const {},
}) => NutritionCalculator(
  table: _table,
  householdChoices: choices,
  meanings: meanings,
).calculate(ingredients: [entry], portions: 4).lines.single;

void main() {
  final soy = {
    HouseholdMeaningKey.of(_entry.raw)!: food('sojasås'),
  };

  test('is missing without an answer and counted as it with one', () {
    final before = _count();
    expect(before.status, NutritionLineStatus.noMatch);
    expect(NutritionMeaning.leavesRoom(before), isTrue);

    final after = _count(meanings: soy);
    expect(after.food?.name, 'Sojasås');
    expect(after.grams, 30);
    expect(after.name, 'sambal badjak');
  });

  test('the household\'s own pick in the nutrition table stands', () {
    final line = _count(
      meanings: soy,
      choices: {NutritionKey.storageKey('sambal badjak')!: 2},
    );
    expect(line.food?.name, 'Majonnäs');
    expect(line.chosenByHousehold, isTrue);
  });

  test('a food the table knows is not swapped', () {
    const known = RecipeIngredient(
      amount: 1,
      unit: 'msk',
      name: 'sojasås',
      raw: '1 msk sojasås',
    );
    final line = _count(
      entry: known,
      meanings: {HouseholdMeaningKey.of(known.raw)!: food('majonnäs')},
    );
    expect(line.food?.name, 'Sojasås');
  });

  test('an answer the table does not know leaves the line missing', () {
    final line = _count(
      meanings: {soy.keys.single: food('okänd kryddpasta')},
    );
    expect(line.status, NutritionLineStatus.noMatch);
    expect(line.name, 'sambal badjak');
  });
}
