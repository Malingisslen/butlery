/// SAFETY (BUT-2546): every path that puts a dish on a party evening either
/// keeps a dish the guests cannot be sure of off it, or says so. Throughout,
/// the household tracks nothing and lets unknown dishes through, which a
/// guest has not agreed to.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _lenient = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {},
  includeUnknownInMenu: true,
);

const _mon = DayOfWeek.mon;
const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

final _scope = MealAllergenScope(household: _lenient);
final _recipes = <String, Recipe>{
  for (final r in [nutDish, unknownDish, safeDish, wishRecipe('soup')]) r.id: r,
  'cake': wishRecipe('cake'),
  'roast': wishRecipe('roast'),
};

/// What the calendar would say about the dishes of [plan].
({Set<String> unsafe, Set<String> unchecked}) _marks(WeeklyMenuPlan plan) =>
    _scope.entryVerdicts(plan, (id) => _recipes[id]);

/// Thursday evening of the party week.
final _thursday = DateTime(2099, 1, 8, 18);
const _thu = DayOfWeek.thu;

HemViewModel _hem(
  WeeklyMenuPlan plan,
  List<Recipe> library, {
  List<HemDishSwap>? swaps,
}) => HemViewModel(
  readWeek: (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
  recipeById: (id) =>
      [...library, safeDish].where((r) => r.id == id).firstOrNull,
  pantry: () async => const [],
  isOnline: () => true,
  library: () => library,
  householdPrefs: () async => _lenient,
  replaceDish: swaps == null
      ? null
      : (swap) async {
          swaps.add(swap);
          return HemDishWrite.saved;
        },
);

Future<void> _loaded(HemViewModel vm) => withClock(
  Clock.fixed(_thursday),
  () async {
    await vm.load();
    await pumpEventQueue();
  },
);

void main() {
  late _MockRepo repo;
  late _MockRecipes recipes;
  late WeeklyMenuPlanService service;
  WeeklyMenuPlan? stored;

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
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    when(() => repo.save(any())).thenAnswer((inv) async {
      stored = inv.positionalArguments.first as WeeklyMenuPlan;
    });
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (inv) => _recipes[inv.positionalArguments.single],
    );
    when(
      () => recipes.fetchFriendRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => null);
  });

  tearDown(() => service.onDispose());

  WeeklyMenuPlanViewModel calendar({bool? scopeOn}) {
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: scopeOn == null ? null : (_) async => _scope,
      allergenScopeOn: scopeOn == null ? null : () => scopeOn,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  /// Monday is a party for guests who eat no nuts.
  WeeklyMenuPlan mondayParty() => partyWeek(
    parties: {_mon: nutFree},
    counts: {_mon: 8},
  );

  group('a suggested week', () {
    for (final scopeOn in [true, false]) {
      test('puts neither a nut dish nor an unread one on the party, per-meal '
          'choice ${scopeOn ? 'on' : 'off'}', () async {
        stored = mondayParty();
        final vm = calendar(scopeOn: scopeOn);
        await vm.loadWeek(partyMonday);

        await vm.applyGeneratedMenu({
          'middag': [nutDish, unknownDish, safeDish],
        }, now: partyMonday);

        final days = {for (final e in vm.plan!.entries) e.recipeId: e.day};
        expect(days['safe'], _mon);
        expect(days['nut'], isNot(_mon));
        expect(days['nut'], isNotNull, reason: 'the household can eat it');
        expect(days['unknown'], isNot(_mon));
      });
    }

    for (final (key, slot) in [
      ('lunch', MealSlot.lunch),
      ('dessert', MealSlot.ovrigt),
    ]) {
      test(
        'puts only a dish known to be free on that day\'s ${slot.name}',
        () async {
          for (final dish in [safeDish, nutDish, unknownDish]) {
            stored = mondayParty();
            final vm = calendar(scopeOn: true);
            await vm.loadWeek(partyMonday);

            await vm.applyGeneratedMenu({
              key: [dish],
            }, now: partyMonday);

            expect(
              vm.plan!.entries.any((e) => e.day == _mon && e.slot == slot),
              dish == safeDish,
              reason: dish.id,
            );
          }
        },
      );
    }

    test('leaves the party empty when no dish is known to be free', () async {
      stored = mondayParty();
      final vm = calendar(scopeOn: true);
      await vm.loadWeek(partyMonday);

      await vm.applyGeneratedMenu({
        'middag': [nutDish, unknownDish],
      }, now: partyMonday);

      expect(vm.plan!.entryAt(_mon, _middag), isNull);
      expect(vm.plan!.entries, hasLength(2));
    });

    test('a party asked for in the wish is made before dishes are placed, '
        'and "Fyll i resten" keeps it', () async {
      const parsed = ParsedMenuRequest(
        slotRequests: [],
        globalAllergenAvoid: {},
        globalDietaryRequire: {},
        dayPins: [],
        eaterCounts: [
          EaterCountPin(
            weekdayIndex: 6,
            mealType: 'middag',
            count: 10,
            isParty: true,
          ),
        ],
        trace: ExtractionTrace(),
        rawPrompt: '',
      );
      // Saturday already has its main dish.
      final week = partyWeek(entries: [partyDish('e', _sat)]);

      final narrowed = WeekFillRest.narrow(
        parsed,
        week,
        const MenuWeekScope(dinnerDays: {1}, fromWeekday: 1),
      );
      final made = WeeklyMenuPlanService.withWishCounts(
        week,
        narrowed.eaterCounts,
      );

      expect(made.isPartyOn(_sat), isTrue);
      expect(made.eaterCountFor(_sat, _middag), 10);
    });
  });

  group('the calendar before the household has been read', () {
    test('already marks what the guests cannot be served', () async {
      stored = saturdayParty(needs: nutFree, main: 'nut', starter: 'unknown');
      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: _MockShopping(),
        readDislikes: () async => const {},
        allergenScope: (_) => Completer<MealAllergenScope>().future,
      );
      addTearDown(vm.dispose);

      await vm.loadWeek(partyMonday);

      expect(vm.isAllergenUnsafe('e-main'), isTrue);
      expect(vm.isAllergenUnchecked('e-starter'), isTrue);
      expect(vm.isAllergenUnsafe('e-dessert'), isFalse);
      expect(vm.isAllergenUnchecked('e-dessert'), isFalse);
    });
  });

  group('a dish put there by hand is marked', () {
    final party = saturdayParty(needs: nutFree);

    test('added at the middag', () {
      final plan = service.addEntry(
        plan: party,
        day: _sat,
        slot: _middag,
        recipe: nutDish,
      );

      expect(_marks(plan).unsafe, {plan.entryAt(_sat, _middag)!.id});
    });

    test('added as a course', () {
      final plan = PartyEdits.addCourse(
        party,
        day: _sat,
        course: PartyCourse.side,
        dish: partyDish('e-side', _sat, recipeId: 'unknown'),
      );

      expect(_marks(plan).unchecked, {'e-side'});
    });

    test('moved there', () {
      final week = party.copyWith(
        entries: [
          ...party.entries,
          partyDish('e-mon', _mon, recipeId: 'nut'),
        ],
      );
      expect(_marks(week).unsafe, isEmpty);

      final moved = service.moveEntry(
        plan: week,
        entryId: 'e-mon',
        toDay: _sat,
        toSlot: _middag,
      );

      // The party moved to Monday with its own main dish; the nut dish is now
      // an ordinary Saturday dinner.
      expect(moved.isPartyOn(_mon), isTrue);
      expect(_marks(moved).unsafe, isEmpty);

      final onParty = service.moveEntry(
        plan: week.copyWith(
          entries: [
            ...party.entries,
            partyDish('e-lunch', _mon, slot: MealSlot.lunch, recipeId: 'nut'),
          ],
        ),
        entryId: 'e-lunch',
        toDay: _sat,
        toSlot: _middag,
      );
      expect(_marks(onParty).unsafe, {'e-lunch'});
    });

    test('swapped with "Byt rätt"', () {
      final plan = service.replaceEntryRecipe(
        plan: party,
        entryId: 'e-starter',
        recipeId: 'nut',
        recipeTitle: 'nut',
      );

      expect(_marks(plan).unsafe, {'e-starter'});
    });

    test('put back by Ångra, on the own week and the household\'s', () {
      final nutParty = saturdayParty(needs: nutFree, starter: 'nut');
      final starter = nutParty.entries.firstWhere((e) => e.id == 'e-starter');
      final removed = service.removeEntry(plan: nutParty, entryId: 'e-starter');

      final own = service.restoreEntry(plan: removed, entry: starter);
      final shared = HouseholdPutBack.onTop(
        removed,
        [starter],
        inTray: {},
        recipeFor: (id) => _recipes[id],
      );

      expect(_marks(own).unsafe, {'e-starter'});
      expect(_marks(shared.plan).unsafe, {'e-starter'});
    });

    test(
      'the finding for that meal names the allergen, and the diet apart',
      () {
        final meat = wishRecipe(
          'meat',
          nuts: TriState.contains,
          vegetarian: TriState.contains,
        );

        final finding = ManualAddCheck.findingAt(
          meat,
          prefs: _lenient,
          dislikes: MealDislikes.none,
          day: _sat,
          slot: _middag,
          guestNeeds: {'nötter', 'vegetarisk'},
        );

        expect(finding.containsAllergens, ['nötter']);
        expect(finding.brokenDiets, ['vegetarisk']);
        expect(finding.needsConfirmation, isTrue);
      },
    );
  });

  test('a passed party no longer keeps a dish off', () {
    final week = saturdayParty(needs: nutFree, main: 'nut');

    withClock(Clock.fixed(DateTime(2099, 1, 12, 12)), () {
      expect(_marks(week).unsafe, isEmpty);
    });
    withClock(Clock.fixed(DateTime(2099, 1, 10, 23)), () {
      expect(_marks(week).unsafe, {'e-main'});
    });
  });

  group('Hem', () {
    final library = [nutDish, unknownDish, safeDish];
    final party = {_thu: nutFree};

    group('a party tonight with no dish', () {
      test('only the dish known to be free is suggested', () async {
        final vm = _hem(partyWeek(parties: party), library);
        addTearDown(vm.dispose);

        await _loaded(vm);

        expect(vm.hero?.recipe?.id, 'safe');
        withClock(Clock.fixed(_thursday), () {
          expect(vm.canSwapSuggestion, isTrue, reason: 'see the control below');
        });
        for (var i = 0; i < 3; i++) {
          await withClock(Clock.fixed(_thursday), vm.nextSuggestion);
          expect(vm.hero?.recipe?.id, 'safe');
        }
      });

      test('nothing is suggested when no dish is known to be free', () async {
        final vm = _hem(partyWeek(parties: party), [nutDish, unknownDish]);
        addTearDown(vm.dispose);

        await _loaded(vm);

        expect(vm.hero, isNull);
      });
    });

    group('"Byt rätt" on tonight\'s party dinner', () {
      WeeklyMenuPlan planned() => partyWeek(
        entries: [partyDish('e', _thu, recipeId: 'planned')],
        parties: party,
      );

      test('only ever swaps to the dish known to be free', () async {
        final swaps = <HemDishSwap>[];
        final vm = _hem(planned(), library, swaps: swaps);
        addTearDown(vm.dispose);
        await _loaded(vm);

        for (var i = 0; i < 3; i++) {
          await withClock(Clock.fixed(_thursday), vm.swapPlannedDish);
          await pumpEventQueue();
        }

        expect(swaps.map((s) => s.to.recipeId).toSet(), {'safe'});
      });

      test('is not offered when no dish is known to be free', () async {
        final vm = _hem(planned(), [nutDish, unknownDish], swaps: []);
        addTearDown(vm.dispose);
        await _loaded(vm);

        expect(vm.canSwapDish, isFalse);
      });
    });
  });
}
