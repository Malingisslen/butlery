/// BUT-2488: the swaps a suggestion was made with are saved on the week's
/// dish, and a dish that is not surely free with them is taken out, never put
/// in the tray. Placement runs through the real [WeeklyMenuPlanService], and
/// verdicts through the real registry and tagger.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import 'dish_swap_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

class _Sources extends HouseholdChoiceSources {
  _Sources(this.snapshot);

  final HouseholdChoiceSnapshot snapshot;

  @override
  HouseholdChoiceSnapshot? latest(String householdId) => snapshot;

  @override
  Future<HouseholdChoiceSnapshot?> ensure(
    String householdId, {
    bool fresh = false,
  }) async => snapshot;
}

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

void main() {
  // Monday of week 15, 2026: not the current week, so placement starts on
  // Monday whatever day the suite runs.
  final mon = DateTime(2026, 4, 6);

  late SwapRig rig;
  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  late Recipe cream;
  late Recipe rice;
  late Map<String, Recipe> library;
  WeeklyMenuPlan? stored;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  void flag(bool on) {
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(() => flags.isEnabled(FeatureFlags.enableDishSwaps)).thenReturn(on);
    TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
  }

  setUp(() async {
    rig = await SwapRig.create();
    flag(true);
    cream = await rig.dish('cream', ['2 dl grädde', '400 g ris']);
    rice = await rig.dish('rice', ['2 dl ris', '1 gul lök']);
    library = {'cream': cream, 'rice': rice};
    stored = null;
    repo = _MockRepo();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
      ),
    );
    when(() => repo.save(any())).thenAnswer((_) async {});
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
  });

  tearDown(() async {
    service.onDispose();
    await rig.dispose();
  });

  Future<WeeklyMenuPlanViewModel> loaded({Set<String>? shared}) async {
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(
      () => recipes.getRecipeById(any()),
    ).thenAnswer((i) => library[i.positionalArguments.single]);
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: (_) async => MealAllergenScope(household: _avoidsMilk),
      allergenScopeOn: () => false,
      householdChoices: _Sources(
        HouseholdChoiceSnapshot([
          HouseholdChoiceSource(
            allergens: shared ?? {'mjölk'},
            diets: const {},
          ),
        ]),
      ),
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(mon);
    await pumpEventQueue();
    return vm;
  }

  Future<SuggestedSwap> swapFor(Recipe recipe) async =>
      (await rig.adaptations.automaticFor(recipe, avoided: _avoidsMilk))!;

  Future<WeeklyMenuPlanViewModel> placed(
    List<Recipe> middagar,
    Map<String, SuggestedSwap> swaps,
  ) async {
    final vm = await loaded();
    await vm.applyGeneratedMenu(
      {'middag': middagar},
      now: mon,
      dishSwaps: swaps,
    );
    return vm;
  }

  List<String> middagIds(WeeklyMenuPlan plan) => [
    for (final e in plan.entries)
      if (e.slot == MealSlot.middag) e.recipeId,
  ];

  /// A week whose Monday lunch already carries [rows] swapped or chosen rows.
  WeeklyMenuPlan weekWithRows(int rows) =>
      WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
        entries: [
          WeeklyMenuPlanEntry(
            id: 'lunch-mon',
            day: DayOfWeek.mon,
            slot: MealSlot.lunch,
            recipeId: 'other',
            recipeTitle: 'Other',
            variants: [
              for (var i = 0; i < rows; i++)
                EntryVariant(
                  ingredientIndex: i,
                  lineHash: 'h$i',
                  chosen: 'x',
                  auto: true,
                ),
            ],
          ),
        ],
      );

  test('the saved dish carries the swaps it was taken with', () async {
    final swap = await swapFor(cream);

    final vm = await placed([cream, rice], {'cream': swap});

    final saved =
        verify(() => repo.save(captureAny())).captured.last as WeeklyMenuPlan;
    final byId = {for (final e in saved.entries) e.recipeId: e};
    expect(byId['cream']!.variants, swap.variants);
    expect(byId['rice']!.variants, isEmpty);
    expect(middagIds(vm.plan!), unorderedEquals(['cream', 'rice']));
  });

  for (final (name, rows) in [
    ('the swapped row', ['3 dl grädde', '400 g ris']),
    ('another row, adding milk', ['2 dl grädde', '400 g ris', '25 g smör']),
  ]) {
    test('a recipe changed after the draw ($name) is dropped', () async {
      final swap = await swapFor(cream);
      library['cream'] = await rig.dish('cream', rows);

      final vm = await placed([cream, rice], {'cream': swap});

      expect(middagIds(vm.plan!), ['rice']);
      expect(vm.overflow, isEmpty);
    });
  }

  test(
    'a swap made for a household week is not used on the own week',
    () async {
      final swap = await swapFor(cream);

      final vm = await placed([cream, rice], {'cream': swap.inWeekOf('hh1')});

      expect(middagIds(vm.plan!), ['rice']);
      expect(vm.overflow, isEmpty);
    },
  );

  test(
    'on a household week only a swap made for that household is used',
    () async {
      final swap = await swapFor(cream);
      for (final (householdId, expected) in [
        ('hh1', ['cream']),
        (null, <String>[]),
        ('hh2', <String>[]),
      ]) {
        stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: mon);

        final vm = await placed([cream], {'cream': swap.inWeekOf(householdId)});

        expect(vm.plan!.householdId, 'hh1', reason: 'premise');
        expect(middagIds(vm.plan!), expected, reason: '$householdId');
      }
    },
  );

  test('with the flag off the dish is dropped, not saved as written', () async {
    final swap = await swapFor(cream);
    flag(false);

    final vm = await placed([cream, rice], {'cream': swap});

    expect(middagIds(vm.plan!), ['rice']);
    expect(vm.overflow, isEmpty);
  });

  test('a swapped dish with no place left never lands in the tray', () async {
    final swap = await swapFor(cream);
    stored = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
      entries: [
        for (final day in DayOfWeek.values)
          WeeklyMenuPlanEntry(
            id: 'm-${day.name}',
            day: day,
            slot: MealSlot.middag,
            recipeId: 'other',
            recipeTitle: 'Other',
          ),
      ],
    );

    final vm = await placed([cream, rice], {'cream': swap});

    expect(
      vm.overflow.map((r) => r.id),
      [
        'rice',
      ],
      reason: 'control: a dish as written waits there',
    );
  });

  test('a week with no room for more rows drops the dish', () async {
    final swap = await swapFor(cream);
    for (final (used, expected) in [
      (kMaxWeekVariants - 1, ['cream']),
      (kMaxWeekVariants, <String>[]),
    ]) {
      stored = weekWithRows(used);

      final vm = await placed([cream], {'cream': swap});

      expect(middagIds(vm.plan!), expected, reason: '$used rows used');
      expect(vm.overflow, isEmpty);
    }
  });

  test(
    'a swap does not keep a dish whose other choice line is not free',
    () async {
      const creamRow = '2 dl grädde';
      final swap = SuggestedSwap(
        freeOf: const {'mjölk'},
        variants: [
          EntryVariant(
            kind: EntryVariantKind.swap,
            ingredientIndex: 0,
            lineHash: LineChoices.hashOf(creamRow),
            chosen: '2 dl havregrädde',
            auto: true,
          ),
        ],
      );
      for (final (second, expected) in [
        ('25 g olja', ['cream']),
        ('25 g smör eller ost', <String>[]),
      ]) {
        final dish = await rig.dish('cream', [creamRow, second]);
        library['cream'] = dish;
        stored = null;

        final vm = await placed([dish], {'cream': swap});

        expect(middagIds(vm.plan!), expected, reason: second);
      }
    },
  );

  group('what the week can take', () {
    Future<WeekAdmission?> admission(WeeklyMenuPlanViewModel vm) =>
        vm.admissionFor(vm.plan!);

    test('the rows already used come off the room, and the flag off leaves '
        'none', () async {
      stored = weekWithRows(3);

      final on = await admission(await loaded());
      flag(false);
      final off = await admission(await loaded());

      expect(on!.swapRoom, kMaxWeekVariants - 3);
      expect(on.householdId, isNull);
      expect(on.shared, isNull);
      expect(off!.swapRoom, 0);
    });

    test(
      'a household week names the household and what is shared there',
      () async {
        stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: mon);

        final it = await admission(await loaded(shared: {'ägg'}));

        expect(it!.householdId, 'hh1');
        expect(it.shared!.trackedAllergens, {'ägg'});
        expect(it.swapRoom, kMaxHouseholdWeekVariants);
      },
    );
  });
}
