/// H-56/H-57: a household week's choices are made against the household's
/// sources, which the week view-model reads in the background after the week
/// is shown or published, so a save never waits for them.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';
import '../../services/menu/entry_choice_fixtures.dart';
import '../../services/menu/household_week_merge_fixtures.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockDiners extends Mock implements DinerProfileRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _hh = 'hh1';

final _margarin = EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: 'margarin',
  reasonKey: 'mjölk',
  auto: true,
);

void main() {
  // Monday of week 50, 2026, the week `mergeWeek` builds.
  final mon = DateTime(2026, 12, 7);
  final kaka = butterOrMargarine();

  late _MockService service;
  late _MockDiners diners;
  late _MockShares shares;
  late _MockRecipes recipes;
  late StreamController<String?> weekWrites;
  late StreamController<LateWeekConflict> lateConflicts;
  late StreamController<RecipeServiceState> recipeStates;
  late WeeklyMenuPlanService realPlacement;
  late List<WeeklyMenuPlan> saved;
  late Completer<List<DinerProfile>> dinersRead;

  setUpAll(() async {
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(kaka);
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    service = _MockService();
    diners = _MockDiners();
    shares = _MockShares();
    recipes = _MockRecipes();
    weekWrites = StreamController<String?>.broadcast();
    lateConflicts = StreamController<LateWeekConflict>.broadcast();
    recipeStates = StreamController<RecipeServiceState>.broadcast();
    when(() => service.weekWrites).thenAnswer((_) => weekWrites.stream);
    when(() => service.lateConflicts).thenAnswer((_) => lateConflicts.stream);
    when(() => recipes.stateStream).thenAnswer((_) => recipeStates.stream);
    when(
      () => recipes.getRecipeById(any()),
    ).thenAnswer((i) => i.positionalArguments.single == 'kaka' ? kaka : null);

    // The placement itself is the real service's; only the repository under
    // it is faked.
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
    realPlacement = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: userService,
    );
    when(
      () => service.addEntry(
        plan: any(named: 'plan'),
        day: any(named: 'day'),
        slot: any(named: 'slot'),
        recipe: any(named: 'recipe'),
      ),
    ).thenAnswer(
      (i) => realPlacement.addEntry(
        plan: i.namedArguments[#plan] as WeeklyMenuPlan,
        day: i.namedArguments[#day] as DayOfWeek,
        slot: i.namedArguments[#slot] as MealSlot,
        recipe: i.namedArguments[#recipe] as Recipe,
      ),
    );
    saved = [];
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((i) async => saved.add(i.positionalArguments.first));

    // Maja, a diner profile avoiding milk, is the one source.
    dinersRead = Completer<List<DinerProfile>>();
    when(
      () => diners.getByHousehold(_hh),
    ).thenAnswer((_) => dinersRead.future);
    when(
      () => shares.getByHousehold(_hh),
    ).thenAnswer((_) async => <HouseholdAllergenShare>[]);
  });

  tearDown(() async {
    realPlacement.onDispose();
    await weekWrites.close();
    await lateConflicts.close();
    await recipeStates.close();
  });

  DinerProfile maja() => DinerProfile(
    id: 'd-maja',
    householdId: _hh,
    name: 'Maja',
    ageBand: DinerAgeBand.child,
    createdBy: mergeMe,
    allergenPreferences: const UserAllergenPreferences(
      trackedAllergens: {'mjölk'},
      trackedDietary: {},
    ),
  );

  WeeklyMenuPlanViewModel viewModel() {
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      householdChoices: HouseholdChoiceSources(
        links: () => HouseholdLinks(
          featureFlags: () => null,
          households: () => null,
          dinerProfiles: () => diners,
          roster: () => null,
          householdService: () => null,
          allergenShares: () => shares,
          currentUserId: () => mergeMe,
        ),
      ),
    );
    addTearDown(() {
      if (!vm.isDisposed) vm.dispose();
    });
    return vm;
  }

  void serves(WeeklyMenuPlan plan) => when(
    () => service.readWeek(any()),
  ).thenAnswer((_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false));

  WeeklyMenuPlanEntry swapped() => mergeDish(
    'e1',
    DayOfWeek.mon,
    MealSlot.middag,
    'kaka',
  ).copyWith(variants: [_margarin]);

  group('a household week with a dish', () {
    test('reads its sources once, then redraws and says who the choice is '
        'for', () async {
      final plan = mergeWeek([swapped()]);
      serves(plan);
      final vm = viewModel();
      var notifications = 0;
      vm.addListener(() => notifications++);

      await vm.loadWeek(mon);
      final entry = vm.plan!.entries.single;

      verify(() => diners.getByHousehold(_hh)).called(1);
      expect(
        vm.choiceNoteFor(entry),
        isNull,
        reason: 'premise: nothing explains the choice before the read lands',
      );
      final before = notifications;

      dinersRead.complete([maja()]);
      await pumpEventQueue();

      expect(notifications, greaterThan(before));
      final note = vm.choiceNoteFor(entry);
      expect(note, isNotNull);
      expect(note!.who!.names, ['Maja']);
      expect(note.variant, _margarin);
    });

    test('a dish added after the read is saved with its choice', () async {
      serves(mergeWeek([mergeDish('e0', DayOfWeek.mon, MealSlot.lunch, 'x')]));
      final vm = viewModel();
      await vm.loadWeek(mon);
      dinersRead.complete([maja()]);
      await pumpEventQueue();

      final ok = await vm.assignRecipe(
        day: DayOfWeek.tue,
        slot: MealSlot.middag,
        recipe: kaka,
      );

      expect(ok, isTrue, reason: 'premise: the dish was placed and saved');
      final added = saved.last.entries.singleWhere((e) => e.recipeId == 'kaka');
      expect(added.variants, [_margarin]);
    });
  });

  group('no read of the household sources', () {
    void expectNoRead() {
      verifyNever(() => diners.getByHousehold(any()));
      verifyNever(() => shares.getByHousehold(any()));
    }

    test('on a person\'s own week', () async {
      serves(
        WeeklyMenuPlan.empty(
          userId: 'u',
          date: mon,
        ).copyWith(entries: [swapped()]),
      );
      final vm = viewModel();

      await vm.loadWeek(mon);
      await pumpEventQueue();

      expect(vm.plan!.entries, hasLength(1), reason: 'premise: it has a dish');
      expect(vm.plan!.householdId, isNull);
      expectNoRead();
    });

    test('on a household week with no dish', () async {
      serves(mergeWeek(const []));
      final vm = viewModel();

      await vm.loadWeek(mon);
      await pumpEventQueue();

      expect(vm.plan!.householdId, _hh, reason: 'premise: a household week');
      expectNoRead();
    });
  });

  test('a read that lands after dispose notifies and throws nothing', () async {
    serves(mergeWeek([swapped()]));
    final vm = viewModel();
    var notifications = 0;
    vm.addListener(() => notifications++);
    await vm.loadWeek(mon);
    verify(() => diners.getByHousehold(_hh)).called(1);
    final before = notifications;

    vm.dispose();
    dinersRead.complete([maja()]);
    await pumpEventQueue();

    expect(notifications, before);
  });
}
