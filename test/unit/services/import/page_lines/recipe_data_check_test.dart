/// Whether the recipe data a page publishes is the whole recipe, so that the
/// AI need not be asked (BUT-2609).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_lines/recipe_data_check.dart';

Recipe _data(
  List<String> ingredients, {
  List<String> steps = const ['Rör ihop allt.'],
}) => Recipe.personal(
  title: 'Plättar',
  description: '',
  mealType: 'Middag',
  ingredients: ingredients,
  instructions: steps,
);

const _page = [
  'Plättar',
  'Ingredienser',
  '3 ägg',
  '6 dl mjölk',
  '3 dl vetemjöl',
  '1 krm salt',
  'Gör så här',
  'Rör ihop allt.',
  'Vi gillar också pannkaka med jordgubbar.',
];

void main() {
  test('data with every food of the page\'s list is whole', () {
    expect(
      RecipeDataCheck.isWhole(
        _data(['3 st ägg', '6 dl mjölk', '3 dl vetemjöl', '1 krm salt']),
        _page,
      ),
      isTrue,
    );
  });

  test('a food only the page\'s own list has makes it incomplete', () {
    final data = _data(['3 ägg', '3 dl vetemjöl', '1 krm salt']);

    expect(RecipeDataCheck.lackingIn(data.ingredients, _page), ['6 dl mjölk']);
    expect(RecipeDataCheck.isWhole(data, _page), isFalse);
  });

  test('a page that shows no list says nothing against the data', () {
    expect(
      RecipeDataCheck.isWhole(_data(['3 ägg', '6 dl mjölk']), const [
        'Plättar',
        'Öppna appen för att läsa mer',
      ]),
      isTrue,
    );
  });

  test('data without steps or rows, or with rows run together, is not '
      'whole', () {
    const all = ['3 ägg', '6 dl mjölk', '3 dl vetemjöl', '1 krm salt'];
    expect(RecipeDataCheck.isWhole(_data(all, steps: [' ']), _page), isFalse);
    expect(RecipeDataCheck.isWhole(_data([]), _page), isFalse);
    expect(
      RecipeDataCheck.isWhole(
        _data(['3 ägg6 dl mjölk3 dl vetemjöl1 krm salt']),
        const ['Plättar'],
      ),
      isFalse,
    );
  });
}
