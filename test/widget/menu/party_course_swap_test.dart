/// SAFETY (BUT-2546): the swap suggestions for a dish of a party, main or
/// not, are held to what the guests need. The household here tracks nothing
/// and lets unknown dishes through.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/service_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/party_fixtures.dart';
import '../../test_support/week_wish_fixtures.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _MockHousehold extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Recipe suggestion(Recipe base, String title) => wishRecipe(
    base.id,
    title: title,
    nuts: base.tagResult!.getAllergenStatus('nötter'),
  );

  setUp(() {
    final recipes = MockUnifiedRecipeService();
    final users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
        includeUnknownInMenu: true,
      ),
    );
    final household = _MockHousehold();
    when(() => household.hasHousehold).thenReturn(false);
    recipes.setRecipeState(
      isInitialized: true,
      recipes: [
        suggestion(nutDish, 'Nötpaj'),
        suggestion(unknownDish, 'Okänd paj'),
        suggestion(safeDish, 'Morotssoppa'),
        wishRecipe(
          'ice',
          title: 'Glass',
          mealType: 'Dessert',
          nuts: safeDish.tagResult!.getAllergenStatus('nötter'),
        ),
        wishRecipe(
          'nutcake',
          title: 'Nötkaka',
          mealType: 'Dessert',
          nuts: nutDish.tagResult!.getAllergenStatus('nötter'),
        ),
      ],
    );
    TestServiceLocator.registerSingleton<HouseholdService>(household);
    TestServiceLocator.registerSingleton<MenuService>(MockMenuService());
    TestServiceLocator.registerSingleton<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerSingleton<OwnProfileReader>(users);
  });

  Future<void> openSheet(
    WidgetTester tester,
    MealSlot slot, {
    int at = 0,
  }) async {
    final plan = saturdayParty(needs: nutFree);
    final vm = _MockVm();
    when(() => vm.plan).thenReturn(plan);
    when(
      () => vm.entriesAt(DayOfWeek.sat, slot),
    ).thenReturn(plan.entriesAt(DayOfWeek.sat, slot));
    final entry = plan.entriesAt(DayOfWeek.sat, slot)[at];
    when(() => vm.entryTitle(entry)).thenReturn('Nu');
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.boxesMadeFrom(entry)).thenReturn(const {});

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showEntryActions(
              context,
              vm: vm,
              entry: entry,
              openRecipe: (_) {},
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('only a dish known to be free is suggested for the main dish', (
    tester,
  ) async {
    await openSheet(tester, MealSlot.middag);

    expect(find.text('Morotssoppa'), findsOneWidget);
    expect(find.text('Nötpaj'), findsNothing);
    expect(find.text('Okänd paj'), findsNothing);
  });

  testWidgets('a starter is offered no swaps, only the search', (tester) async {
    await openSheet(tester, MealSlot.ovrigt);

    expect(find.text('Morotssoppa'), findsNothing);
    expect(find.text('Byt mot'), findsNothing);
  });

  testWidgets('only a dessert known to be free is suggested for the dessert', (
    tester,
  ) async {
    await openSheet(tester, MealSlot.ovrigt, at: 1);

    expect(find.text('Glass'), findsOneWidget);
    expect(find.text('Nötkaka'), findsNothing);
    expect(find.text('Morotssoppa'), findsNothing);
  });
}
