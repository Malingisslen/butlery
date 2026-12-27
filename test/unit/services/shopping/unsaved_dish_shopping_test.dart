/// BUT-681: rows bought for a linked recipe that is not saved name the dish
/// and no recipe, since the page's id exists nowhere.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/widgets/shopping/shopping_row_extras.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';

ShoppingItemOrigins _cream(String title) {
  final recipe = LinkedRecipe.fromAnswer(
    linkedRecipeAnswer({'title': title}),
  ).recipe;
  final items = RecipePantryCheck.check(recipe, portions: 4).toBuy;
  return items
      .singleWhere((item) => item.name.toLowerCase().contains('grädde'))
      .origins!;
}

void main() {
  test('the row keeps the dish name and no recipe id', () {
    final entry = _cream('Dillkött').entries.single;

    expect(entry.recipeName, 'Dillkött');
    expect(entry.recipeId, isEmpty);
  });

  test('it is still there after it has been stored and read', () {
    final read = ShoppingItemOrigins.fromMap(_cream('Dillkött').toMap())!;

    expect(read.entries.single.recipeName, 'Dillkött');
    expect(read.dishCount, 1);
  });

  test('two such dishes on one row stay two', () {
    final row = ShoppingItemOrigins.join(
      _cream('Dillkött'),
      _cream('Kalops'),
    )!;

    expect(row.dishCount, 2);
    expect(
      shoppingDishLine(AppLocalizationsSv(), row),
      'Dillkött, Kalops',
    );
  });

  test('a third such dish joining the two is counted once', () {
    final two = ShoppingItemOrigins.join(
      _cream('Dillkött'),
      _cream('Kalops'),
    );

    final row = ShoppingItemOrigins.join(two, _cream('Janssons'))!;

    expect(row.dishCount, 3);
  });
}
