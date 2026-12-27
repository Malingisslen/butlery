// test/unit/views/recipe_detail/recipe_detail_actions_scaling_test.dart
//
// BUT-1322: RecipeDetailActions owns the portion state behind the recipe
// detail view AND the add-to-shopping handlers (generateShoppingListFromRecipe
// / showAddToCartConfirmation read `currentPortions`). It resolves the
// household-size default itself — a separate copy of the logic in
// CookingModeViewModel — so the cooking-mode tests do NOT cover it.

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockUserService extends Mock implements UserService {}

class _MockAnalyticsService extends Mock implements AnalyticsService {}

void main() {
  late Recipe testRecipe;

  setUpAll(() {
    // RecipeDetailActions resolves UserService/AnalyticsService via the
    // production ServiceLocator (bridged to GetIt).
    ServiceLocator.initialize(DIContainer());
  });

  setUp(() {
    testRecipe = RecipeFactory.build(
      id: 'recipe-1',
      title: 'Test Recipe',
      portions: 4,
      ingredients: ['2 dl mjol', '3 st agg', '1 tsk salt'],
      instructions: ['Step 1'],
    );
  });

  tearDown(() {
    final getIt = GetIt.instance;
    if (getIt.isRegistered<UserService>()) {
      getIt.unregister<UserService>();
    }
    if (getIt.isRegistered<AnalyticsService>()) {
      getIt.unregister<AnalyticsService>();
    }
  });

  void registerUserService(int? size) {
    final mockUser = _MockUserService();
    when(() => mockUser.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 't@t.se',
        joinedAt: DateTime(2024, 1, 1),
        lastActiveAt: DateTime(2024, 1, 1),
        householdSize: size,
      ),
    );
    final getIt = GetIt.instance;
    if (getIt.isRegistered<UserService>()) {
      getIt.unregister<UserService>();
    }
    getIt.registerSingleton<UserService>(mockUser);
    if (!getIt.isRegistered<OwnProfileReader>()) {
      registerUserServiceRoles(getIt);
    }
  }

  _MockAnalyticsService registerAnalytics() {
    final mock = _MockAnalyticsService();
    when(
      () => mock.logPortionScalingApplied(
        recipeId: any(named: 'recipeId'),
        source: any(named: 'source'),
        fromPortions: any(named: 'fromPortions'),
        toPortions: any(named: 'toPortions'),
      ),
    ).thenAnswer((_) async {});
    final getIt = GetIt.instance;
    if (getIt.isRegistered<AnalyticsService>()) {
      getIt.unregister<AnalyticsService>();
    }
    getIt.registerSingleton<AnalyticsService>(mock);
    return mock;
  }

  group('syncWithRecipe, when the recipe\'s own portion count changes', () {
    test('shows the new count beside its amounts, and the old one after '
        'Ångra', () {
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);

      actions.syncWithRecipe(testRecipe.copyWith(portions: 6));
      expect(actions.currentPortions, 6);
      expect(actions.scaledIngredients, testRecipe.ingredients);

      actions.syncWithRecipe(testRecipe);
      expect(actions.currentPortions, 4);
      expect(actions.scaledIngredients, testRecipe.ingredients);
    });

    test('a recipe that had none gets its first count', () {
      final before = testRecipe.copyWith(portions: 0);
      final actions = RecipeDetailActions()..initializeScaling(before);
      actions.syncWithRecipe(testRecipe);
      expect(actions.currentPortions, 4);
      expect(actions.scaledIngredients, testRecipe.ingredients);
    });

    test('a count the user chose is kept, scaled from the new one', () {
      registerAnalytics();
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);
      actions.onPortionChanged(8, const ['x']);
      actions.syncWithRecipe(testRecipe.copyWith(portions: 2));
      expect(actions.currentPortions, 8);
      // 2 dl for 2 portions is 8 dl for 8.
      expect(actions.scaledIngredients.first, contains('8 dl'));
    });
  });

  group('RecipeDetailActions.initializeScaling (BUT-1322)', () {
    test('household default pre-scales the initial state that feeds '
        'add-to-shopping, and logs it as household_default', () {
      registerUserService(6);
      final analytics = registerAnalytics();

      final actions = RecipeDetailActions()..initializeScaling(testRecipe);

      // currentPortions is what generateShoppingListFromRecipe /
      // showAddToCartConfirmation hand to the shopping handlers.
      expect(actions.currentPortions, 6);
      // '2 dl mjol' scaled from 4 → 6 portions (×1.5) = '3 dl mjol'.
      expect(actions.scaledIngredients.first, contains('3'));
      expect(actions.scaledIngredients.first, contains('dl'));

      verify(
        () => analytics.logPortionScalingApplied(
          recipeId: 'recipe-1',
          source: 'household_default',
          fromPortions: 4,
          toPortions: 6,
        ),
      ).called(1);
    });

    test('a dish cooked for two evenings opens at that number, and the '
        'household size arriving later does not change it (BUT-2540)', () {
      registerUserService(6);
      final analytics = registerAnalytics();

      final actions = RecipeDetailActions(plannedPortions: 8)
        ..initializeScaling(testRecipe);

      expect(actions.currentPortions, 8);
      expect(actions.scaledIngredients.first, contains('4 dl'));
      expect(actions.refreshHouseholdDefault(testRecipe), isFalse);
      expect(actions.currentPortions, 8);
      verify(
        () => analytics.logPortionScalingApplied(
          recipeId: 'recipe-1',
          source: 'planned_portions',
          fromPortions: 4,
          toPortions: 8,
        ),
      ).called(1);
    });

    test('no UserService registered keeps the pre-BUT-1322 init', () {
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);

      expect(actions.currentPortions, 4);
      expect(actions.scaledIngredients, testRecipe.ingredients);
    });

    test('household equal to recipe portions: no scaling and no bogus '
        'analytics event', () {
      registerUserService(4);
      final analytics = registerAnalytics();

      final actions = RecipeDetailActions()..initializeScaling(testRecipe);

      expect(actions.currentPortions, 4);
      expect(actions.scaledIngredients, testRecipe.ingredients);
      // The scaling event is a per-open monetization signal — a no-op open
      // must not pollute it with from==to noise.
      verifyNever(
        () => analytics.logPortionScalingApplied(
          recipeId: any(named: 'recipeId'),
          source: any(named: 'source'),
          fromPortions: any(named: 'fromPortions'),
          toPortions: any(named: 'toPortions'),
        ),
      );
    });

    test('manual override logs once per open and skips the unit-toggle '
        're-fire with unchanged portions', () {
      registerUserService(6);
      final analytics = registerAnalytics();
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);
      clearInteractions(analytics); // drop the household_default open event

      // The unit-conversion toggle re-fires the callback with UNCHANGED
      // portions — that is not an override and must not log.
      actions.onPortionChanged(6, const ['2 dl mjol']);
      verifyNever(
        () => analytics.logPortionScalingApplied(
          recipeId: any(named: 'recipeId'),
          source: any(named: 'source'),
          fromPortions: any(named: 'fromPortions'),
          toPortions: any(named: 'toPortions'),
        ),
      );

      // First real change logs the override (from the household default)...
      actions.onPortionChanged(2, const ['1 dl mjol']);
      // ...further changes in the same open do not (per-open signal, not a
      // tap counter).
      actions.onPortionChanged(8, const ['4 dl mjol']);

      verify(
        () => analytics.logPortionScalingApplied(
          recipeId: 'recipe-1',
          source: 'manual_override',
          fromPortions: 6,
          toPortions: 2,
        ),
      ).called(1);
      verifyNever(
        () => analytics.logPortionScalingApplied(
          recipeId: any(named: 'recipeId'),
          source: any(named: 'source'),
          fromPortions: any(named: 'fromPortions'),
          toPortions: 8,
        ),
      );
      expect(actions.currentPortions, 8);
      expect(actions.scaledIngredients, const ['4 dl mjol']);
    });

    // BUT-1515: on a cold deep-link the UserService profile can still be null
    // when initializeScaling runs. refreshHouseholdDefault re-applies the
    // household default once the profile loads.
    test('BUT-1515: re-applies the household default when the profile loads '
        'after init (boot race)', () {
      // Cold deep-link — no profile yet at init → falls back to recipe portions.
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);
      expect(actions.currentPortions, 4);

      // Profile finishes loading with a household size of 6.
      registerUserService(6);
      final analytics = registerAnalytics();

      final changed = actions.refreshHouseholdDefault(testRecipe);

      expect(changed, isTrue);
      expect(actions.currentPortions, 6);
      // '2 dl mjol' scaled from 4 → 6 (×1.5) = '3 dl mjol'.
      expect(actions.scaledIngredients.first, contains('3'));
      expect(actions.scaledIngredients.first, contains('dl'));
      verify(
        () => analytics.logPortionScalingApplied(
          recipeId: 'recipe-1',
          source: 'household_default',
          fromPortions: 4,
          toPortions: 6,
        ),
      ).called(1);
    });

    test('BUT-1515: a manual override during the boot race is never clobbered '
        'by the late profile load', () {
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);
      // User scales by hand before the profile loads.
      actions.onPortionChanged(2, const ['1 dl mjol']);
      expect(actions.currentPortions, 2);

      registerUserService(6);
      final changed = actions.refreshHouseholdDefault(testRecipe);

      expect(changed, isFalse);
      expect(actions.currentPortions, 2);
      expect(actions.scaledIngredients, const ['1 dl mjol']);
    });

    test('BUT-1515: refresh is an idempotent no-op when the household default '
        'was already applied at init', () {
      registerUserService(6);
      final analytics = registerAnalytics();
      final actions = RecipeDetailActions()..initializeScaling(testRecipe);
      clearInteractions(analytics); // drop the init household_default event

      final changed = actions.refreshHouseholdDefault(testRecipe);

      expect(changed, isFalse);
      expect(actions.currentPortions, 6);
      verifyNever(
        () => analytics.logPortionScalingApplied(
          recipeId: any(named: 'recipeId'),
          source: any(named: 'source'),
          fromPortions: any(named: 'fromPortions'),
          toPortions: any(named: 'toPortions'),
        ),
      );
    });

    test('BUT-1515: refresh never auto-scales a null-portions recipe', () {
      final noPortions = RecipeFactory.build(
        id: 'recipe-2',
        title: 'No portions',
        portions: null,
        ingredients: const ['2 dl mjol', '3 st agg'],
        instructions: const ['Step 1'],
      );
      final actions = RecipeDetailActions()..initializeScaling(noPortions);
      expect(actions.currentPortions, 1);

      registerUserService(6);
      final changed = actions.refreshHouseholdDefault(noPortions);

      expect(changed, isFalse);
      expect(actions.currentPortions, 1);
      expect(actions.scaledIngredients, noPortions.ingredients);
    });

    test('a recipe with NO portion count is never auto-scaled — amounts stay '
        'as printed and no analytics fires (BUT-1322 review)', () {
      registerUserService(6);
      final analytics = registerAnalytics();
      final noPortions = RecipeFactory.build(
        id: 'recipe-2',
        title: 'No portions',
        portions: null,
        ingredients: const ['2 dl mjol', '3 st agg'],
        instructions: const ['Step 1'],
      );

      final actions = RecipeDetailActions()..initializeScaling(noPortions);

      // A null base has no meaningful "per N people" semantics — auto-applying
      // household=6 with a fabricated base of 1 would sextuple every amount.
      expect(
        actions.currentPortions,
        1,
        reason: 'null-portions recipe must not jump to the household size',
      );
      expect(actions.scaledIngredients, noPortions.ingredients);
      verifyNever(
        () => analytics.logPortionScalingApplied(
          recipeId: any(named: 'recipeId'),
          source: any(named: 'source'),
          fromPortions: any(named: 'fromPortions'),
          toPortions: any(named: 'toPortions'),
        ),
      );
    });
  });

  group('a recipe without portions (R-87)', () {
    Recipe portionless() => RecipeFactory.build(
      id: 'recipe-b',
      portions: null,
      ingredients: ['2 dl mjol', 'salt'],
    );

    test('a batch scales the lines and keeps the portions at 1', () {
      final recipe = portionless();
      final actions = RecipeDetailActions()..initializeScaling(recipe);

      actions.onBatchChanged(BatchSize.two, const ['x']);

      expect(actions.batch, BatchSize.two);
      expect(actions.currentPortions, 1);
      expect(actions.scaledIngredients, const ['x']);
    });

    test('a rewritten recipe keeps the batch', () {
      final recipe = portionless();
      final actions = RecipeDetailActions()
        ..initializeScaling(recipe)
        ..onBatchChanged(BatchSize.two, const ['x']);

      actions.syncWithRecipe(
        recipe.copyWith(ingredients: ['3 dl mjol', 'salt']),
      );

      expect(actions.batch, BatchSize.two);
      expect(actions.scaledIngredients.first, contains('6 dl'));
      expect(actions.scaledIngredients.last, 'salt');
    });

    test('a recipe that gets portions drops the batch', () {
      final recipe = portionless();
      final actions = RecipeDetailActions()
        ..initializeScaling(recipe)
        ..onBatchChanged(BatchSize.four, const ['x']);

      actions.syncWithRecipe(recipe.copyWith(portions: 4));

      expect(actions.batch, BatchSize.one);
      expect(actions.currentPortions, 4);
    });

    test('the household size is not applied', () {
      registerUserService(6);
      final recipe = portionless();
      final actions = RecipeDetailActions()..initializeScaling(recipe);
      expect(actions.refreshHouseholdDefault(recipe), isFalse);
      expect(actions.batch, BatchSize.one);
      expect(actions.scaledIngredients, recipe.ingredients);
    });
  });
}
