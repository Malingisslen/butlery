library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_adapt_handler.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../unit/viewmodels/menu/dish_swap_fixtures.dart';
import 'adapt_harness.dart';

class _Flags extends Mock implements FeatureFlagService {}

class _Permission extends Mock implements PermissionService {}

class _User extends Mock implements UserService {}

const _cream = '2 dl vispgrädde';

void main() {
  setUpAll(BaseUnitTest.setupUnit);

  setUp(() async {
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    addTearDown(prod.ServiceLocator.reset);
    final flags = _Flags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    final permission = _Permission();
    when(() => permission.currentUserId).thenReturn('u1');
    final user = _User();
    when(
      () => user.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.none);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<PermissionService>(permission);
    TestServiceLocator.registerMock<UserService>(user);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
  });

  for (final (need, warnings) in [('mjölk', 1), ('ägg', 0)]) {
    testWidgets('an egg row swapped in for $need', (tester) async {
      tester.view.physicalSize = const Size(400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final variants = [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(_cream),
          chosen: '2 ägg',
          kind: EntryVariantKind.portionSwap,
          reasonKey: need,
        ).sharedBy((
          group: 0,
          self: false,
          names: const ['Elsa'],
          unnamed: 0,
          nth: 1,
          portions: 1,
          total: 4,
        )),
      ];
      late SwapRig rig;
      late Recipe recipe;
      late RecipeDetailViewModel page;
      await tester.runAsync(() async {
        rig = await SwapRig.create();
        recipe = await rig.dish('d1', [_cream, '4 dl ris']);
        final recipes = MockUnifiedRecipeService()
          ..setRecipeState(recipes: [recipe], isInitialized: true);
        TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
        page = RecipeDetailViewModel(
          recipe: recipe,
          recipeService: recipes,
          weekVariants: variants,
          logView: false,
        );
        page.cookedRecipe;
        await pumpEventQueue();
      });
      addTearDown(rig.dispose);
      addTearDown(page.dispose);

      await tester.pumpWidget(
        adaptApp(
          Provider<RecipeAdapt?>.value(
            value: null,
            child: RecipeDetailContent(
              viewModel: page,
              scaledIngredients: recipe.ingredients,
              currentPortions: 4,
              onPortionChanged: (_, _) {},
              tabbed: false,
              userAllergenPrefs: const {'ägg'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('till Elsa'), findsOneWidget, reason: 'premise');
      expect(find.text('innehåller ägg'), findsNWidgets(warnings));
    });
  }
}
