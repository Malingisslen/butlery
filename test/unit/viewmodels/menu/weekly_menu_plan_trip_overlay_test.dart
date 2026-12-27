// Hushållet del 5b, panel condition 3: a trip is laid over the household
// week in memory only. Every save the week menu makes is built on the
// stored week, so the traveller never lands in `awayBySlot` and a stored
// "everyone" stays null; the readers (dislikes, allergen marks) see the
// overlay. The service is mocked for its I/O only; the saved week is the
// one the view model built.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

class _Trips implements HouseholdTripRepository {
  List<HouseholdTrip> stored = [];

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async => [
    ...stored,
  ];

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

// Monday 2026-12-21; Erik is away Tuesday and Wednesday.
final _monday = DateTime(2026, 12, 21);
final _now = DateTime(2026, 12, 21, 9);
const _roster = ['malin', 'erik', 'kid'];
final _erikAway = HouseholdTrip(
  uid: 'erik',
  from: DateTime(2026, 12, 22),
  to: DateTime(2026, 12, 23),
);
const _tripDays = [DayOfWeek.tue, DayOfWeek.wed];

WeeklyMenuPlan _week() => WeeklyMenuPlan(
  id: 'h1_2026-W52',
  userId: 'h1',
  weekStartDate: _monday,
  entries: const [
    WeeklyMenuPlanEntry(
      id: 'e-tue',
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'Lasagne',
    ),
  ],
  householdId: 'h1',
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

/// The stored week had nobody ticked and nobody away on the trip's days,
/// so a save built on it must still have neither there.
void _expectTripNotStored(WeeklyMenuPlan week) {
  for (final day in _tripDays) {
    for (final slot in kPresenceSlots) {
      expect(week.presenceBySlot[day]?[slot], isNull, reason: '$day $slot');
      expect(week.awayBySlot[day]?[slot], isNull, reason: '$day $slot');
    }
  }
}

void main() {
  late _MockService service;
  late _Trips repo;
  late List<WeeklyMenuPlan> saved;
  late List<WeeklyMenuPlan> resolvedScopes;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    repo = _Trips()..stored = [_erikAway];
    final recipes = _MockRecipes();
    saved = [];
    resolvedScopes = [];
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn('h1');
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: _week(), readFailed: false),
    );
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => {
        'erik': {'svamp'},
      },
      allergenScope: (plan) async {
        resolvedScopes.add(plan);
        return MealAllergenScope(household: UserAllergenPreferences.none);
      },
      allergenScopeOn: () => true,
      householdTrips: HouseholdTripService(
        repository: repo,
        currentUserId: () => 'malin',
      ),
      tripRoster: () async => _roster,
    );
  });

  tearDown(() => vm.dispose());

  Future<void> open() async {
    await vm.loadWeek(_monday);
    await vm.refreshTrips();
    // Premise: the overlay is active, or no assertion below means anything.
    expect(
      vm.tripOverlay
          .overlaid(vm.plan)!
          .awayBySlot[DayOfWeek.tue]![MealSlot.middag],
      contains('erik'),
    );
  }

  void run(String name, Future<void> Function() body) =>
      test(name, () => withClock(Clock.fixed(_now), body));

  group('a save with the trip laid over the week stores the week without '
      'it', () {
    run('setSlotPresence on another day', () async {
      await open();

      expect(
        await vm.setSlotPresence(
          DayOfWeek.thu,
          MealSlot.middag,
          ['malin', 'erik'],
          away: ['kid'],
        ),
        isTrue,
      );

      _expectTripNotStored(saved.single);
      expect(saved.single.awayBySlot[DayOfWeek.thu]?[MealSlot.middag], [
        'kid',
      ]);
    });

    run('setSlotPresence on a trip day, as "Vilka äter?" sends it', () async {
      await open();

      // The sheet keeps the traveller's stored tick (everyone ticked) and
      // unticks only the kid.
      await vm.setSlotPresence(
        DayOfWeek.tue,
        MealSlot.middag,
        ['malin', 'erik'],
        away: ['kid'],
      );

      final week = saved.single;
      expect(week.awayBySlot[DayOfWeek.tue]?[MealSlot.middag], ['kid']);
      expect(week.presentMemberIdsFor(DayOfWeek.tue, MealSlot.middag), [
        'malin',
        'erik',
      ]);
      expect(week.awayBySlot[DayOfWeek.wed], isNull);
      expect(week.presenceBySlot[DayOfWeek.wed], isNull);
    });

    run('setDayPresence', () async {
      await open();

      expect(
        await vm.setDayPresence(DayOfWeek.fri, ['malin'], away: ['kid']),
        isTrue,
      );

      _expectTripNotStored(saved.single);
    });

    run('applyGeneratedMenu, whose dislikes still see the trip', () async {
      await open();
      WeeklyMenuPlan? existing;
      MealDislikes? dislikes;
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: _monday,
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          dislikes: any(named: 'dislikes'),
          allowedAt: any(named: 'allowedAt'),
          dinnerDays: any(named: 'dinnerDays'),
        ),
      ).thenAnswer((inv) {
        existing = inv.namedArguments[#existing] as WeeklyMenuPlan?;
        dislikes = inv.namedArguments[#dislikes] as MealDislikes?;
        return WeeklyMenuDistributionResult(
          plan: existing!.copyWith(
            entries: [
              ...existing!.entries,
              const WeeklyMenuPlanEntry(
                id: 'e-wed',
                day: DayOfWeek.wed,
                slot: MealSlot.middag,
                recipeId: 'r2',
                recipeTitle: 'Svampsoppa',
              ),
            ],
          ),
          overflow: const [],
        );
      });

      final placed = await vm.applyGeneratedMenu({
        'middag': [RecipeFactory.build(id: 'r2', title: 'Svampsoppa')],
      });

      expect(placed, 1);
      _expectTripNotStored(existing!);
      _expectTripNotStored(saved.single);
      expect(saved.single.entries.map((e) => e.id), ['e-tue', 'e-wed']);
      // The generator's dislikes skip Erik on his trip days only.
      final soup = RecipeFactory.build(
        id: 'soup',
        title: 'Soppa',
        mealType: 'middag',
        ingredients: const ['500 g svamp'],
      );
      expect(dislikes!.avoids(soup, DayOfWeek.tue, MealSlot.middag), isFalse);
      expect(dislikes!.avoids(soup, DayOfWeek.thu, MealSlot.middag), isTrue);
    });

    run('a dish swap', () async {
      await open();
      when(
        () => service.replaceEntryRecipe(
          plan: any(named: 'plan'),
          entryId: 'e-tue',
          recipeId: 'r3',
          recipeTitle: 'Tacos',
          recipeImageUrl: any(named: 'recipeImageUrl'),
        ),
      ).thenAnswer((inv) {
        final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
        return plan.copyWith(
          entries: [
            for (final e in plan.entries)
              e.id == 'e-tue'
                  ? WeeklyMenuPlanEntry(
                      id: e.id,
                      day: e.day,
                      slot: e.slot,
                      recipeId: 'r3',
                      recipeTitle: 'Tacos',
                    )
                  : e,
          ],
        );
      });

      expect(
        await vm.replaceEntryRecipe(
          entryId: 'e-tue',
          recipeId: 'r3',
          recipeTitle: 'Tacos',
        ),
        isTrue,
      );

      _expectTripNotStored(saved.single);
      expect(saved.single.entries.single.recipeId, 'r3');
    });

    run('taking a fridge box as a trip day\'s lunch', () async {
      await open();
      final box = MealBox(
        id: 'box1',
        recipeId: 'chili',
        recipeTitle: 'Chili',
        location: MealBoxLocation.fridge,
        storedOn: DateTime(2026, 12, 18),
        count: 3,
      );

      expect(
        await vm.setLunchbox(DayOfWeek.wed, Lunchbox.fromStock(box)),
        isTrue,
      );

      _expectTripNotStored(saved.single);
      expect(
        saved.single.boxAt(DayOfWeek.wed, MealSlot.lunch)?.mealBoxId,
        'box1',
      );
    });
  });

  run('the week on screen stays the stored one', () async {
    await open();

    expect(vm.plan!.awayBySlot, isEmpty);
    expect(vm.plan!.presenceBySlot, isEmpty);
  });

  run('the allergen marks are read again when a trip is added and when it '
      'is removed', () async {
    repo.stored = [];
    await vm.loadWeek(_monday);
    await vm.refreshTrips();
    await pumpEventQueue();
    final before = resolvedScopes.length;
    expect(before, greaterThan(0), reason: 'premise: the marks were read');
    expect(resolvedScopes.last.awayBySlot, isEmpty);

    repo.stored = [_erikAway];
    await vm.refreshTrips();
    await pumpEventQueue();

    expect(resolvedScopes.length, before + 1);
    expect(
      resolvedScopes.last.allergenAwayIdsFor(DayOfWeek.tue, MealSlot.lunch),
      {'erik'},
    );

    repo.stored = [];
    await vm.refreshTrips();
    await pumpEventQueue();

    expect(resolvedScopes.length, before + 2);
    expect(
      resolvedScopes.last.allergenAwayIdsFor(DayOfWeek.tue, MealSlot.lunch),
      isEmpty,
    );
    expect(saved, isEmpty, reason: 'reading trips saves nothing');
  });
}
