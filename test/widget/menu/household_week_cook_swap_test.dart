/// Hushållet del 7: a dish a child cooks is swapped for quick dishes only.
/// Drives the real dish sheet through `showMealActions` and the real pool read
/// (`DaySuggestionSheet.readPool` over the locator), so the cook id handed to
/// the pool narrowing at the call site is what the test observes.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/service_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/week_wish_fixtures.dart';
import 'household_week_harness.dart';

class _MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

void main() {
  late MockUserService userService;
  late MockUnifiedRecipeService poolRecipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(hhWeek(const []));
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    userService = MockUserService();
    stubOwnPreferences(
      userService,
      const UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
        includeUnknownInMenu: true,
      ),
    );
    final household = _MockHouseholdService();
    when(() => household.hasHousehold).thenReturn(false);
    poolRecipes = MockUnifiedRecipeService();
    TestServiceLocator.registerSingleton<HouseholdService>(household);
    TestServiceLocator.registerSingleton<MenuService>(MockMenuService());
    TestServiceLocator.registerSingleton<UnifiedRecipeService>(poolRecipes);
    TestServiceLocator.registerSingleton<OwnProfileReader>(userService);
  });

  Recipe recipe(String id, int minutes) => RecipeFactory.build(
    id: id,
    title: 'Rätt $id',
    mealType: 'Middag',
    timeMinutes: minutes,
  );

  const child = HouseholdRosterMember(
    memberId: 'kid1',
    type: HouseholdMemberType.profile,
    displayName: 'Lisa',
    isMinor: true,
  );
  final roster = [...hhRoster, child];

  /// Opens Monday's middag dish sheet on a household week where [cookId]
  /// cooks the dish and the pool holds a quick and a slow recipe.
  Future<void> openSheetCookedBy(
    WidgetTester tester,
    String cookId, {
    List<Recipe>? pool,
    String? wish,
  }) async {
    poolRecipes.setRecipeState(
      isInitialized: true,
      recipes: pool ?? [recipe('quick', 20), recipe('slow', 90)],
    );
    final wishes = WeekWishes(
      currentUserId: () => 'me',
      loadLexicon: () => const CodeLexiconProvider().load(),
    );
    TestServiceLocator.registerSingleton<WeekWishes>(wishes);
    final service = HouseholdWeekService();
    addTearDown(service.writes.close);
    final plan = hhWeek([
      hhDish('a', DayOfWeek.mon, 'Pannkakor').withCook(cookId),
      hhDish('b', DayOfWeek.tue, 'Linsgryta'),
    ]);
    final recipes = MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: MockShopping(),
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(hhNow);
    if (wish != null) {
      await wishes.record(vm.plan!.weekStartDate, wish, adds: false);
    }
    final household = HouseholdWeekViewModel(
      loadRoster: () async => roster,
      currentUserId: () => 'me',
      isAdult: () => true,
      seen: SeenChangesStore(writeDelay: Duration.zero),
    );
    addTearDown(household.dispose);
    await household.show(vm.plan);
    await tester.pumpWidget(
      hhApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMealActions(
                context,
                vm: vm,
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                openRecipe: (_) {},
                household: household,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder swap(String id) => find.byKey(ValueKey('dish-sheet-swap-$id'));

  testWidgets('a child cooks: only dishes of at most 30 minutes are offered', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(tester, 'kid1');

      expect(swap('quick'), findsOneWidget, reason: 'the pool read worked');
      expect(swap('slow'), findsNothing);
      await hhLeave(tester);
    });
  });

  testWidgets('an adult cooks: a slow dish is offered as well', (tester) async {
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(tester, 'erik');

      expect(swap('quick'), findsOneWidget);
      expect(swap('slow'), findsOneWidget);
      await hhLeave(tester);
    });
  });

  // BUT-2628: "Byt mot" follows what the week was asked to be.
  testWidgets('a week wished "utan nötter" never offers the cashew wok', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(
        tester,
        'erik',
        pool: [cashewWok(), safeVeg()],
        wish: 'utan nötter',
      );

      expect(swap('safe'), findsOneWidget, reason: 'the pool read worked');
      expect(swap('cashew'), findsNothing);
      expect(find.text(cashewTitle), findsNothing);
      expect(
        find.text('Varför inte fler? 1 följer inte önskemålet.'),
        findsOneWidget,
      );
      await hhLeave(tester);
    });
  });

  testWidgets('few dishes: what allergies kept out and what is in the week '
      'are counted', (tester) async {
    stubOwnPreferences(
      userService,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
        includeUnknownInMenu: true,
      ),
    );
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(
        tester,
        'erik',
        pool: [
          cashewWok(),
          recipe('untagged', 20),
          safeVeg('r-a'),
          safeVeg('r-b'),
          safeVeg(),
        ],
      );

      expect(swap('safe'), findsOneWidget, reason: 'the pool read worked');
      expect(
        find.text(
          'Varför inte fler? 2 passar inte säkert allergier och kost '
          'och 1 finns redan i veckan.',
        ),
        findsOneWidget,
      );
      await hhLeave(tester);
    });
  });

  testWidgets('three dishes offered: nothing is said about the hidden ones', (
    tester,
  ) async {
    stubOwnPreferences(
      userService,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
        includeUnknownInMenu: true,
      ),
    );
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(
        tester,
        'erik',
        pool: [cashewWok(), safeVeg('s1'), safeVeg('s2'), safeVeg('s3')],
      );

      for (final id in ['s1', 's2', 's3']) {
        expect(swap(id), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('dish-sheet-why-few')), findsNothing);
      await hhLeave(tester);
    });
  });

  testWidgets('without a wish the same pool offers the cashew wok', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(tester, 'erik', pool: [cashewWok(), safeVeg()]);

      expect(swap('cashew'), findsOneWidget);
      await hhLeave(tester);
    });
  });

  testWidgets('"vegetariskt, max 30 min" offers no meat and nothing slow', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      await openSheetCookedBy(
        tester,
        'erik',
        pool: [meatDish(), slowVeg(), safeVeg()],
        wish: 'vegetariskt, max 30 min',
      );

      expect(swap('safe'), findsOneWidget);
      expect(swap('meat'), findsNothing);
      expect(swap('slow'), findsNothing);
      await hhLeave(tester);
    });
  });
}
