/// BUT-2483 D3: the placement guide saves a dish's choice with the week,
/// made against the allergen scope it read with the week, whether the dish
/// was placed by hand or by "Placera resten automatiskt". A household week,
/// a week whose cap is full and a session that read no scope save none.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_placement_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../services/menu/entry_choice_fixtures.dart';

class _MockWeeklyMenuPlanService extends Mock
    implements WeeklyMenuPlanService {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

final _weekStart = DateTime(2026, 4, 6);

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

/// Vegan only: the placement guard reads allergens, so "Placera resten
/// automatiskt" places the dish, and the choice serves the diet.
const _vegan = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {'vegansk'},
);

WeeklyMenuPlan _plan({
  List<WeeklyMenuPlanEntry> entries = const [],
  String? household,
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u-1', _weekStart),
  userId: 'u-1',
  weekStartDate: _weekStart,
  entries: entries,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
  householdId: household,
);

/// A dish holding all [kMaxWeekVariants] rows, in övrigt on Sunday so it
/// takes no middag the session places on.
WeeklyMenuPlanEntry _fullDish() => WeeklyMenuPlanEntry(
  id: 'full',
  day: DayOfWeek.sun,
  slot: MealSlot.ovrigt,
  recipeId: 'other',
  recipeTitle: 'other',
  variants: [
    for (var i = 0; i < kMaxWeekVariants; i++)
      EntryVariant(
        ingredientIndex: i,
        lineHash: LineChoices.hashOf(smorEllerMargarin),
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      ),
  ],
);

void main() {
  final kaka = butterOrMargarine();

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(DateTime(2026));
  });

  late _MockWeeklyMenuPlanService service;
  late WeeklyMenuPlanService realService;
  late List<WeeklyMenuPlan> savedPlans;

  setUp(() {
    service = _MockWeeklyMenuPlanService();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(null);
    realService = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: userService,
    );
    savedPlans = [];
    when(() => service.saveRevisionQueued(any())).thenAnswer((inv) async {
      savedPlans.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    when(
      () => service.addEntry(
        plan: any(named: 'plan'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
      ),
    ).thenAnswer(
      (inv) => realService.addEntry(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        day: inv.namedArguments[#day] as DayOfWeek,
        slot: inv.namedArguments[#slot] as MealSlot,
        recipe: inv.namedArguments[#recipe] as Recipe,
      ),
    );
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: any(named: 'weekStart'),
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
        dinnerDays: any(named: 'dinnerDays'),
        allowedAt: any(named: 'allowedAt'),
      ),
    ).thenAnswer(
      (inv) => realService.distributeFromGeneratedMenu(
        generated: inv.namedArguments[#generated] as Map<String, List<Recipe>>,
        weekStart: inv.namedArguments[#weekStart] as DateTime,
        existing: inv.namedArguments[#existing] as WeeklyMenuPlan?,
        now: _weekStart,
        dayPins: const [],
        allowedAt:
            inv.namedArguments[#allowedAt]
                as bool Function(Recipe, DayOfWeek, MealSlot)?,
      ),
    );
  });

  void week(WeeklyMenuPlan plan) {
    when(
      () => service.readWeek(any()),
    ).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
  }

  var scopeReads = 0;

  Future<MenuPlacementViewModel> session({
    UserAllergenPreferences household = _avoidsMilk,
    bool scopeOn = true,
  }) async {
    scopeReads = 0;
    final vm = MenuPlacementViewModel(
      service: service,
      generated: {
        'middag': [kaka],
      },
      weekStart: _weekStart,
      readDislikes: () async => const {},
      allergenScope: (_) async {
        scopeReads++;
        return MealAllergenScope(household: household);
      },
      allergenScopeOn: () => scopeOn,
    );
    addTearDown(vm.dispose);
    await vm.init();
    return vm;
  }

  WeeklyMenuPlanEntry savedKaka() =>
      savedPlans.single.entries.singleWhere((e) => e.recipeId == 'kaka');

  test('a dish placed by hand is saved with its choice, and the calendar is '
      'handed the same plan', () async {
    week(_plan());
    final vm = await session();

    vm.placeSelectedAt(DayOfWeek.mon);
    final result = await vm.confirm();

    expect(savedKaka().variants.single.chosen, 'margarin');
    expect(result!.plan.entries.single.variants.single.chosen, 'margarin');
  });

  test('a dish placed by "Placera resten automatiskt" is saved with its '
      'choice', () async {
    week(_plan());
    final vm = await session(household: _vegan);

    expect(vm.placeRemainingAutomatically(), 0);
    await vm.confirm();

    final variant = savedKaka().variants.single;
    expect(variant.chosen, 'margarin');
    expect(variant.reasonKey, 'vegansk');
  });

  test('a household week is saved without a choice', () async {
    week(_plan(household: 'h1'));
    final vm = await session();

    vm.placeSelectedAt(DayOfWeek.mon);
    await vm.confirm();

    expect(savedKaka().variants, isEmpty);
  });

  test('a week whose cap is full is saved without a choice on the new '
      'dish', () async {
    week(_plan(entries: [_fullDish()]));
    final vm = await session();

    vm.placeSelectedAt(DayOfWeek.mon);
    await vm.confirm();

    expect(savedKaka().variants, isEmpty);
  });

  test('with the per-meal choice off no scope is read and no choice is '
      'saved', () async {
    week(_plan());
    final vm = await session(scopeOn: false);

    vm.placeSelectedAt(DayOfWeek.mon);
    await vm.confirm();

    expect(scopeReads, 0);
    expect(savedKaka().variants, isEmpty);
  });

  test('the scope is read once per week load, not again to choose', () async {
    week(_plan());
    final vm = await session();

    vm.placeSelectedAt(DayOfWeek.mon);
    await vm.confirm();

    expect(scopeReads, 1);
  });

  test('a dish that stood on the week before is saved as it was', () async {
    week(
      _plan(
        entries: const [
          WeeklyMenuPlanEntry(
            id: 'plain',
            day: DayOfWeek.mon,
            slot: MealSlot.ovrigt,
            recipeId: 'kaka',
            recipeTitle: 'kaka',
          ),
        ],
      ),
    );
    final vm = await session();

    vm.placeSelectedAt(DayOfWeek.tue);
    await vm.confirm();

    final byId = {for (final e in savedPlans.single.entries) e.id: e};
    expect(byId['plain']!.variants, isEmpty);
    expect(byId.values.where((e) => e.variants.isNotEmpty), hasLength(1));
  });
}
