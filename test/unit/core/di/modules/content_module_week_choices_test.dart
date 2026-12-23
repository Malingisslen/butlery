/// BUT-2483 D3: the week service the app resolves finds a copied dish's
/// recipe in memory, so "Kopiera veckan" makes the dish's choice for the
/// new week.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../services/menu/entry_choice_fixtures.dart';
import '../../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

void main() {
  setUpAll(() => registerFallbackValue(_FakeWeeklyMenuPlan()));

  test(
    'a copied dish gets its choice from the registered week service',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = GetIt.asNewInstance();
      addTearDown(container.reset);
      await ContentModule().configure(container);

      final mon = DateTime(2026, 4, 6);
      final nextMon = DateTime(2026, 4, 13);
      final kaka = butterOrMargarine();
      final repo = _MockRepo();
      final saved = <WeeklyMenuPlan>[];
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: mon,
        ),
      ).thenAnswer(
        (_) async => WeeklyMenuPlan(
          id: 'u_w15',
          userId: 'u',
          weekStartDate: mon,
          entries: const [
            WeeklyMenuPlanEntry(
              id: 'src',
              day: DayOfWeek.tue,
              slot: MealSlot.middag,
              recipeId: 'kaka',
              recipeTitle: 'kaka',
            ),
          ],
          createdAt: DateTime(2026, 4, 1),
          updatedAt: DateTime(2026, 4, 1),
        ),
      );
      when(
        () => repo.fetchForWeek(
          userId: any(named: 'userId'),
          weekStart: nextMon,
        ),
      ).thenAnswer((_) async => null);
      when(() => repo.save(any())).thenAnswer((inv) async {
        saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
      });
      final users = _MockUserService();
      when(() => users.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u',
          displayName: 'Test',
          email: 't@example.com',
          joinedAt: DateTime(2026, 1, 1),
          lastActiveAt: DateTime(2026, 1, 1),
          allergenPreferences: const UserAllergenPreferences(
            trackedAllergens: {'mjölk'},
            trackedDietary: {},
          ),
          settingsMerged: true,
        ),
      );
      final recipes = _MockRecipes();
      when(() => recipes.getRecipeById(any())).thenReturn(null);
      when(() => recipes.getRecipeById('kaka')).thenReturn(kaka);
      container
        ..allowReassignment = true
        ..registerSingleton<WeeklyMenuPlanRepository>(repo)
        ..registerSingleton<UserService>(users)
        ..registerSingleton<UnifiedRecipeService>(recipes)
        ..registerSingleton<MenuShoppingListGenerator>(_MockShopping());

      final service = container<WeeklyMenuPlanService>();
      expect(
        await service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon),
        1,
      );

      expect(saved.single.entries.single.variants.single.chosen, 'margarin');
    },
  );
}
