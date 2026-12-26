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

class _MockHousehold extends Mock implements HouseholdService {}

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
      ],
    );
    TestServiceLocator.registerSingleton<HouseholdService>(household);
    TestServiceLocator.registerSingleton<MenuService>(MockMenuService());
    TestServiceLocator.registerSingleton<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerSingleton<OwnProfileReader>(users);
  });

  Future<void> openSheet(WidgetTester tester, MealSlot slot) async {
    final plan = saturdayParty(needs: nutFree);
    final vm = _MockVm();
    when(() => vm.plan).thenReturn(plan);
    when(
      () => vm.entriesAt(DayOfWeek.sat, slot),
    ).thenReturn(plan.entriesAt(DayOfWeek.sat, slot));
    when(
      () => vm.entryTitle(plan.entriesAt(DayOfWeek.sat, slot).first),
    ).thenReturn('Nu');
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(
      () => vm.boxesMadeFrom(plan.entriesAt(DayOfWeek.sat, slot).first),
    ).thenReturn(const {});

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMealActions(
              context,
              vm: vm,
              day: DayOfWeek.sat,
              slot: slot,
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

  for (final (slot, part) in [
    (MealSlot.middag, 'the main dish'),
    (MealSlot.ovrigt, 'a course'),
  ]) {
    testWidgets('only a dish known to be free is suggested for $part', (
      tester,
    ) async {
      await openSheet(tester, slot);

      expect(find.text('Morotssoppa'), findsOneWidget);
      expect(find.text('Nötpaj'), findsNothing);
      expect(find.text('Okänd paj'), findsNothing);
    });
  }
}
