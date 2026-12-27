/// BUT-2483 D2: a dish the suggestion took only because a choice line frees
/// it stays in the week only where that choice is saved on the dish. Where
/// it cannot be saved (the week's 12 chosen rows used up, no allergen scope
/// in memory, a household week) the dish is dropped. It never goes to the
/// tray: a tray dish is placed later by hand or in the next week, where the
/// wish it was taken against is not known.
///
/// Placement runs through the real [WeeklyMenuPlanService]; only the
/// repository and the recipe list are faked.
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
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart' show ChoiceAdmitted;
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../services/menu/entry_choice_fixtures.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

const _avoidsGluten = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

final _margarin = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: 'margarin',
  reasonKey: 'mjölk',
  auto: true,
);

void main() {
  // Monday of week 15, 2026: not the current week, so placement starts on
  // Monday whatever day the suite runs.
  final mon = DateTime(2026, 4, 6);
  final kaka = butterOrMargarine();
  final gratang = butterAndCream();

  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  WeeklyMenuPlan? stored;
  int? placedCount;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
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

  tearDown(() => service.onDispose());

  WeeklyMenuPlanViewModel viewModel({
    UserAllergenPreferences? household = _avoidsMilk,
    bool scopeOn = false,
  }) {
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (i) => {'kaka': kaka, 'gratang': gratang}[i.positionalArguments.single],
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: household == null
          ? null
          : (_) async => MealAllergenScope(household: household),
      allergenScopeOn: () => scopeOn,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  WeeklyMenuPlan lastSaved() =>
      verify(() => repo.save(captureAny())).captured.last as WeeklyMenuPlan;

  /// A week whose Monday lunch already carries [rows] chosen rows.
  WeeklyMenuPlan weekWithRows(int rows) =>
      WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
        entries: [
          WeeklyMenuPlanEntry(
            id: 'lunch-mon',
            day: DayOfWeek.mon,
            slot: MealSlot.lunch,
            recipeId: 'annan',
            recipeTitle: 'Annan',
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

  ChoiceAdmitted byChoice(Set<String> ids, {Set<String> wish = const {}}) =>
      (recipeIds: ids, wishAllergens: wish);

  Future<WeeklyMenuPlanViewModel> placed(
    List<Recipe> middagar, {
    ChoiceAdmitted? admitted,
    UserAllergenPreferences? household = _avoidsMilk,
  }) async {
    final vm = viewModel(household: household);
    await vm.loadWeek(mon);
    await pumpEventQueue();
    placedCount = await vm.applyGeneratedMenu(
      {'middag': middagar},
      now: mon,
      choiceAdmitted: admitted,
    );
    return vm;
  }

  Iterable<String> middagIds(WeeklyMenuPlan plan) => [
    for (final e in plan.entries)
      if (e.slot == MealSlot.middag) e.recipeId,
  ];

  group('whether a suggestion may take a dish by choice', () {
    Future<WeeklyMenuPlanViewModel> loaded({
      UserAllergenPreferences? household = _avoidsMilk,
      bool scopeOn = false,
    }) async {
      final vm = viewModel(household: household, scopeOn: scopeOn);
      await vm.loadWeek(mon);
      await pumpEventQueue();
      return vm;
    }

    Future<WeekAdmission?> admission(WeeklyMenuPlanViewModel vm) =>
        vm.admissionFor(vm.plan!);

    test('yes on the person\'s own week with the scope loaded, and no swaps '
        'while the flag is off', () async {
      final it = await admission(await loaded());
      expect(it, isNotNull);
      expect(it!.shared, isNull);
      expect(it.swapRoom, 0);
    });

    test('no on a household week whose sources cannot be read', () async {
      stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: mon);
      final vm = await loaded();
      expect(vm.plan!.householdId, 'hh1', reason: 'premise');
      expect(await admission(vm), isNull);
    });

    test('no with the per-meal choice on', () async {
      expect(await admission(await loaded(scopeOn: true)), isNull);
    });

    test('no with no allergen scope', () async {
      expect(await admission(await loaded(household: null)), isNull);
    });
  });

  test('a dish taken by choice is placed with its choice and saved', () async {
    final vm = await placed([kaka], admitted: byChoice({'kaka'}));

    final entry = vm.plan!.entries.single;
    expect(entry.recipeId, 'kaka');
    expect(entry.variants, [_margarin]);
    expect(lastSaved().entries.single.variants, [_margarin]);
    expect(vm.overflow, isEmpty);
  });

  group('the week\'s 12 chosen rows', () {
    test('a dish whose one row makes exactly 12 stays', () async {
      stored = weekWithRows(kMaxWeekVariants - 1);
      final vm = await placed([kaka], admitted: byChoice({'kaka'}));

      expect(middagIds(vm.plan!), ['kaka']);
      expect(vm.overflow, isEmpty);
    });

    test('a dish whose row would make 13 is dropped, not put in the '
        'tray', () async {
      stored = weekWithRows(kMaxWeekVariants);
      final vm = await placed([kaka], admitted: byChoice({'kaka'}));

      expect(middagIds(vm.plan!), isEmpty);
      expect(middagIds(lastSaved()), isEmpty);
      expect(vm.overflow, isEmpty);
      expect(placedCount, 0);
    });

    test('a dish needing two rows with room for one is dropped, not half '
        'chosen', () async {
      stored = weekWithRows(kMaxWeekVariants - 1);
      final vm = await placed([gratang], admitted: byChoice({'gratang'}));

      expect(middagIds(vm.plan!), isEmpty);
      expect(middagIds(lastSaved()), isEmpty);
      expect(vm.overflow, isEmpty);
    });

    test('control: the same dish not taken by choice is placed as before, '
        'without a choice', () async {
      stored = weekWithRows(kMaxWeekVariants);
      final vm = await placed([kaka]);

      expect(middagIds(vm.plan!), ['kaka']);
      expect(vm.overflow, isEmpty);
    });
  });

  test('with no allergen scope the dish is dropped', () async {
    final vm = await placed(
      [kaka],
      admitted: byChoice({'kaka'}),
      household: null,
    );

    expect(vm.plan!.entries, isEmpty);
    expect(lastSaved().entries, isEmpty);
    expect(vm.overflow, isEmpty);
  });

  group('a wish allergen the household does not avoid', () {
    test('is chosen against: margarine is free of both', () async {
      final vm = await placed(
        [kaka],
        admitted: byChoice({'kaka'}, wish: {'mjölk'}),
        household: _avoidsGluten,
      );

      expect(vm.plan!.entries.single.variants, [_margarin]);
      expect(vm.overflow, isEmpty);
      // What the shopping list, the recipe page and cooking mode read.
      final saved = vm.plan!.entries.single.variants;
      expect(EntryChoices.shoppingNames(kaka, saved), {0: 'margarin'});
      expect(EntryChoices.picksToCook(kaka, saved), {0: 'margarin'});
    });

    test('a dish whose only milk-free alternative carries the household\'s '
        'gluten is dropped', () async {
      final vm = await placed(
        [gratang],
        admitted: byChoice({'gratang'}, wish: {'mjölk'}),
        household: _avoidsGluten,
      );

      expect(middagIds(vm.plan!), isEmpty);
      expect(vm.overflow, isEmpty);
    });
  });

  group('a week with no middag left', () {
    WeeklyMenuPlan fullWeek() =>
        WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          entries: [
            for (final day in DayOfWeek.values)
              WeeklyMenuPlanEntry(
                id: 'm-${day.name}',
                day: day,
                slot: MealSlot.middag,
                recipeId: 'annan',
                recipeTitle: 'Annan',
              ),
          ],
        );

    test('a dish taken by choice that does not fit stays out of the tray, so '
        'it cannot be dragged in or placed next week', () async {
      stored = fullWeek();
      final vm = await placed([kaka], admitted: byChoice({'kaka'}));

      expect(vm.overflow, isEmpty);
      expect(vm.overflowTotal, 0);
    });

    test(
      'control: the same dish not taken by choice waits in the tray',
      () async {
        stored = fullWeek();
        final vm = await placed([kaka]);

        expect(vm.overflow.map((r) => r.id), ['kaka']);
      },
    );
  });

  test('a household week carries no choices, so the dish is taken out', () {
    final choices = WeekEntryChoices(
      recipeFor: (id) => id == 'kaka' ? kaka : null,
      scopeFor: (_) => MealAllergenScope(household: _avoidsMilk),
    );
    final week =
        WeeklyMenuPlan.emptyHousehold(
          householdId: 'hh1',
          date: mon,
        ).copyWith(
          entries: [
            WeeklyMenuPlanEntry.create(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'kaka',
              recipeTitle: 'kaka',
            ),
          ],
        );
    final chosen = choices.apply(week, null);
    expect(chosen.entries.single.variants, isEmpty, reason: 'premise');

    final held = choices.keepChosen(chosen, null, recipeIds: {'kaka'});

    expect(held.plan.entries, isEmpty);
    expect(held.removed.single.recipeId, 'kaka');
  });

  group('a dish whose recipe is not loaded', () {
    final scope = MealAllergenScope(household: _avoidsMilk);
    final week = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'kaka',
          recipeTitle: 'kaka',
        ).copyWith(variants: [_margarin]),
      ],
    );

    WeekEntryChoices choices(Recipe? recipe) =>
        WeekEntryChoices(recipeFor: (_) => recipe, scopeFor: (_) => scope);

    test('is taken out, though its choice is saved', () {
      final held = choices(null).keepChosen(week, null, recipeIds: {'kaka'});

      expect(held.plan.entries, isEmpty);
      expect(held.removed.single.recipeId, 'kaka');
    });

    test('control: loaded, the saved choice keeps it', () {
      final held = choices(kaka).keepChosen(week, null, recipeIds: {'kaka'});

      expect(held.plan.entries.single.recipeId, 'kaka');
      expect(held.removed, isEmpty);
    });
  });

  test('a wish allergen nobody could check keeps a dish out, even where the '
      'meal lets unknown allergens through', () {
    final scope = MealAllergenScope(household: UserAllergenPreferences.none);
    final entry = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'kaka',
      recipeTitle: 'kaka',
    ).copyWith(variants: [_margarin]);
    final plan = WeeklyMenuPlan.empty(
      userId: 'u',
      date: DateTime(2026, 12, 7),
    ).copyWith(entries: [entry]);
    expect(
      scope.entrySafeWith(kaka, entry, {'mjölk'}, plan: plan),
      isTrue,
      reason: 'control: the stored margarine frees mjölk',
    );
    // kaka's tag result says nothing about gluten: unknown.
    expect(
      scope.entrySafeWith(kaka, entry, {'mjölk', 'gluten'}, plan: plan),
      isFalse,
    );
  });
}
