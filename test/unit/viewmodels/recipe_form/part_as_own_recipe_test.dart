/// BUT-2518/2519 del 5c: "Spara X som eget recept?" creates the typed-in part
/// as a recipe through the ordinary create path.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form/part_as_own_recipe.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _Delegate extends Mock implements PersonalRecipeDelegate {}

void main() {
  late _Delegate delegate;
  late MockUnifiedRecipeService service;

  const draft = TypedPartDraft(
    heading: 'Vaniljkräm',
    ingredientLines: ['5 dl mjölk', '4 äggulor'],
    stepLines: ['Vispa'],
  );

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeBuilder().build());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    delegate = _Delegate();
    service = MockUnifiedRecipeService()
      ..setRecipeState(
        currentUserId: 'u1',
        isInitialized: true,
        personalOperations: PersonalRecipeOperations(delegate),
      );
  });

  test(
    'creates a personal recipe from the typed rows, owned by the user',
    () async {
      Recipe? created;
      when(() => delegate.createRecipeFrom(any())).thenAnswer((i) async {
        created = i.positionalArguments.single as Recipe;
        return 'new-id';
      });
      final dish = RecipeBuilder()
          .withTitle('Prinsesstårta')
          .withMealType('Dessert')
          .build();

      final ok = await PartAsOwnRecipe.save(service, draft, dish: dish);

      expect(ok, isTrue);
      expect(created!.title, 'Vaniljkräm');
      expect(created!.core.ingredients, ['5 dl mjölk', '4 äggulor']);
      expect(created!.core.instructions, ['Vispa']);
      expect(created!.core.createdBy, 'u1');
      expect(created!.core.mealType, MealTypes.grundrecept);
    },
  );

  test('a refused create says false and never throws', () async {
    when(() => delegate.createRecipeFrom(any())).thenAnswer((_) async => null);
    final ok = await PartAsOwnRecipe.save(
      service,
      draft,
      dish: RecipeBuilder().build(),
    );
    expect(ok, isFalse);
  });

  test('a throwing create says false', () async {
    when(() => delegate.createRecipeFrom(any())).thenThrow(StateError('off'));
    final ok = await PartAsOwnRecipe.save(
      service,
      draft,
      dish: RecipeBuilder().build(),
    );
    expect(ok, isFalse);
  });
}
