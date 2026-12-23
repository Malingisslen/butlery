// BUT-2530: Fyll i resten av veckan and Börja planera om through the week
// menu's view model, and the Ångra that puts the week back. The plan service
// is the real one over an in-memory repository, so the saves and the box
// takes are the ones the app would write; the suggestion is the real
// MenuService with the code lexicon.
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/week_list_follower.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockProfile extends Mock implements OwnProfileReader {}

/// The week store, in memory, with each save's box takes kept beside it.
class _Repo implements WeeklyMenuPlanRepository {
  final List<WeeklyMenuPlan> saves = [];
  final List<List<MealBoxTake>> takes = [];
  WeeklyMenuPlan? stored;
  Object? saveError;

  @override
  Future<void> save(WeeklyMenuPlan plan) => saveWithMealBoxTakes(plan, []);

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> boxTakes,
  ) async {
    final error = saveError;
    if (error != null) throw error;
    saves.add(plan);
    takes.add(boxTakes);
    stored = plan;
  }

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async => stored;

  @override
  Future<int> deleteAllByUser(String userId) async => 0;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async => const [];

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) async => 0;
}

final _monday = DateTime(2026, 4, 13);
final _thursday = DateTime(2026, 4, 16, 9);
const _everyDay = {...DayOfWeek.values};

WeeklyMenuPlanEntry _middag(DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: 'e-${day.name}',
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

WeeklyMenuPlan _week({
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
  Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
  Map<DayOfWeek, Map<MealSlot, List<String>>> presenceBySlot = const {},
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', _monday),
  userId: 'u1',
  weekStartDate: _monday,
  entries: entries,
  lunchboxes: lunchboxes,
  eaterCounts: eaterCounts,
  presenceBySlot: presenceBySlot,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
  revId: 'rev-0',
);

List<Recipe> _pool(int n) => [
  for (var i = 0; i < n; i++)
    RecipeFactory.build(id: 'r$i', title: 'Rätt $i', mealType: 'middag'),
];

Recipe _fishDish(String id) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {'fisk'},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 4, 1),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

/// Monday to Wednesday cooked, Thursday to Sunday open.
WeeklyMenuPlan _thursdayWeek() => _week(
  entries: [
    _middag(DayOfWeek.mon, 'r0'),
    _middag(DayOfWeek.tue, 'r1'),
    _middag(DayOfWeek.wed, 'r2'),
  ],
);

final _freezerBox = MealBox(
  id: 'box-1',
  recipeId: 'r-box',
  recipeTitle: 'Lasagne',
  location: MealBoxLocation.freezer,
  storedOn: DateTime(2026, 4, 1),
  count: 2,
);

void main() {
  late _Repo repo;
  late WeeklyMenuPlanService service;
  late _MockRecipes recipes;
  late WeeklyMenuPlanViewModel vm;
  late MenuService menus;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    repo = _Repo();
    final profile = _MockProfile();
    when(() => profile.currentUserProfile).thenReturn(null);
    service = WeeklyMenuPlanService(repository: repo, userService: profile);
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.recipes).thenReturn(const []);
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(
      () => recipes.getRecipeById('r-box'),
    ).thenReturn(RecipeFactory.build(id: 'r-box', title: 'Lasagne'));
    menus = MenuService(
      lexiconProvider: const CodeLexiconProvider(),
      random: Random(3),
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      stockLunchFill: StockLunchFill(
        enabled: () => true,
        readBoxes: () async => [_freezerBox],
        householdPrefs: () async => UserAllergenPreferences.none,
      ),
    );
  });

  tearDown(() => vm.dispose());

  /// One Fyll i resten or Börja planera om as the week screen runs it: the
  /// scope, the empty-field wish, the scoped suggestion and its placement.
  /// Returns the Ångra the receipt would arm.
  Future<WeekRewind?> act(
    WeekAction action,
    List<Recipe> pool, {
    Set<DayOfWeek> lunchboxDays = const {},
  }) async {
    final plan = vm.plan!;
    final scope = WeekFillRest.scopeFor(
      action,
      plan,
      now: _thursday,
      dinnerDays: _everyDay,
    );
    final wish = WeekFillRest.defaultWish(scope.dinnerDays.length);
    final generated = await menus.generateMenuFromPrompt(
      wish,
      pool,
      scope: scope,
    );
    final parsed = await menus.parsePrompt(wish, scope: scope);
    WeekRewind? rewind;
    await vm.applyGeneratedMenu(
      generated,
      now: _thursday,
      parsedRequest: WeekFillRest.narrow(
        parsed!,
        WeekFillRest.baseFor(action, plan, _thursday),
        scope,
      ),
      replaceExisting: action != WeekAction.fillRest,
      lunchboxDays: lunchboxDays,
      onPublished: (_, base) => rewind = WeekRewind(
        before: base!,
        publishedRevId: vm.plan!.revId,
      ),
    );
    return rewind;
  }

  Future<T> onThursday<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_thursday), body);

  group('Fyll i resten', () {
    test('on Thursday leaves Monday to Wednesday as they were and fills one '
        'new middag on each open day, with no dish twice', () async {
      await onThursday(() async {
        final before = _thursdayWeek();
        vm.adoptPlan(before);

        await act(WeekAction.fillRest, _pool(12));

        final week = vm.plan!;
        for (final kept in before.entries) {
          final now = week.entries.singleWhere((e) => e.id == kept.id);
          expect(now.day, kept.day);
          expect(now.recipeId, kept.recipeId);
        }
        final added = week.entries.where(
          (e) => !before.entries.any((b) => b.id == e.id),
        );
        expect(added.map((e) => e.day).toSet(), {
          DayOfWeek.thu,
          DayOfWeek.fri,
          DayOfWeek.sat,
          DayOfWeek.sun,
        });
        expect(added.every((e) => e.slot == MealSlot.middag), isTrue);
        final ids = week.entries.map((e) => e.recipeId).toList();
        expect(ids.toSet(), hasLength(ids.length), reason: 'no dish twice');
        expect(vm.hasOverflow, isFalse);
        expect(repo.saves, hasLength(1), reason: 'one save per action');
      });
    });

    test('a fixed day is kept: the fish rule for Friday lands on Friday, '
        'and the filled days stay', () async {
      menus = MenuService(
        lexiconProvider: const CodeLexiconProvider(),
        random: Random(3),
        recurringRules: () => [
          RecurringDayRule(
            day: DayOfWeek.fri,
            meal: MealSlot.middag,
            text: 'Fisk',
          ),
        ],
      );
      await onThursday(() async {
        final before = _thursdayWeek();
        vm.adoptPlan(before);

        await act(WeekAction.fillRest, [..._pool(12), _fishDish('fish-a')]);

        final week = vm.plan!;
        final friday = week.entries.singleWhere(
          (e) => e.day == DayOfWeek.fri && e.slot == MealSlot.middag,
        );
        expect(friday.recipeId, 'fish-a');
        for (final kept in before.entries) {
          final now = week.entries.singleWhere((e) => e.id == kept.id);
          expect(now.recipeId, kept.recipeId);
        }
        final ids = week.entries.map((e) => e.recipeId).toList();
        expect(ids.toSet(), hasLength(ids.length), reason: 'no dish twice');
      });
    });

    test('a filled day between open ones is left as it was', () async {
      await onThursday(() async {
        final friday = _middag(DayOfWeek.fri, 'r5');
        vm.adoptPlan(_week(entries: [..._thursdayWeek().entries, friday]));

        await act(WeekAction.fillRest, _pool(12));

        final onFriday = vm.plan!.entriesAt(DayOfWeek.fri, MealSlot.middag);
        expect(onFriday.single.id, friday.id);
        expect(onFriday.single.recipeId, 'r5');
        expect(vm.plan!.entries, hasLength(7));
      });
    });

    test('a short recipe list places what it has, and nothing is left '
        'unplaced', () async {
      await onThursday(() async {
        vm.adoptPlan(_thursdayWeek());

        // r0–r2 are already in the week, so two recipes are left for four
        // open days.
        await act(WeekAction.fillRest, _pool(5));

        expect(vm.plan!.entries, hasLength(5));
        expect(vm.plan!.entries.map((e) => e.recipeId).toSet(), {
          'r0',
          'r1',
          'r2',
          'r3',
          'r4',
        });
        expect(vm.hasOverflow, isFalse);
      });
    });

    test('Ångra gives back exactly the week before', () async {
      await onThursday(() async {
        final before = _thursdayWeek();
        vm.adoptPlan(before);
        final rewind = await act(WeekAction.fillRest, _pool(12));

        expect(await vm.rewindWeek(rewind!), isTrue);

        expect(vm.plan!.entries.map((e) => e.id), [
          for (final e in before.entries) e.id,
        ]);
        expect(repo.saves, hasLength(2), reason: 'one save for the Ångra');
        expect(repo.stored!.entries, hasLength(3));
      });
    });
  });

  group('Börja planera om and Ångra', () {
    final sundayBox = BoxSlots.lunch(DayOfWeek.sun);
    WeeklyMenuPlan planned() => _week(
      entries: [
        _middag(DayOfWeek.mon, 'r0'),
        _middag(DayOfWeek.thu, 'r1'),
        _middag(DayOfWeek.fri, 'r2'),
      ],
      lunchboxes: {
        BoxSlots.lunch(DayOfWeek.sat): const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: DayOfWeek.fri,
          portions: 2,
        ),
      },
      eaterCounts: {
        DayOfWeek.thu: {MealSlot.middag: 6},
      },
      presenceBySlot: {
        DayOfWeek.fri: {
          MealSlot.middag: ['m1'],
        },
      },
    );

    test('Ångra gives back the dishes, the lunchboxes with their fromDay, '
        'the eater counts, and the freezer box it had taken', () async {
      await onThursday(() async {
        final before = planned();
        vm.adoptPlan(before);

        final rewind = await act(
          WeekAction.replan,
          _pool(12),
          lunchboxDays: {DayOfWeek.sun},
        );
        expect(
          vm.plan!.lunchboxes[sundayBox]?.mealBoxId,
          'box-1',
          reason: 'premise: the suggestion took a box from the freezer',
        );
        expect(
          repo.takes.single.single.portions,
          isNotNull,
          reason: 'premise: the take was written with the suggestion',
        );
        expect(
          vm.plan!.entriesAt(DayOfWeek.thu, MealSlot.middag).single.id,
          isNot('e-thu'),
          reason: 'premise: Thursday was planned again',
        );

        expect(await vm.rewindWeek(rewind!), isTrue);

        final week = vm.plan!;
        expect(week.entries.map((e) => (e.id, e.recipeId)), [
          for (final e in before.entries) (e.id, e.recipeId),
        ]);
        expect(week.lunchboxes.keys, before.lunchboxes.keys);
        final saturday = week.lunchboxes[BoxSlots.lunch(DayOfWeek.sat)]!;
        expect(saturday.fromDay, DayOfWeek.fri);
        expect(saturday.portions, 2);
        expect(week.eaterCounts, before.eaterCounts);
        expect(week.presenceBySlot, before.presenceBySlot);
        expect(repo.saves, hasLength(2));
        final given = repo.takes.last.single;
        expect(given.boxId, 'box-1');
        expect(given.key, MealBox.dateKey(DateTime(2026, 4, 19)));
        expect(given.portions, isNull, reason: 'the take is removed');
        expect(vm.hasOverflow, isFalse);
      });
    });

    test('Ångra after another change does nothing and saves nothing', () async {
      await onThursday(() async {
        vm.adoptPlan(planned());
        final rewind = await act(WeekAction.replan, _pool(12));
        final thursday = vm.plan!.entriesAt(DayOfWeek.thu, MealSlot.middag);
        expect(await vm.removeEntry(thursday.single.id), isTrue);
        final changed = vm.plan;
        final saves = repo.saves.length;

        expect(rewind!.armedOn(vm.plan), isFalse);
        expect(await vm.rewindWeek(rewind), isFalse);

        expect(repo.saves, hasLength(saves));
        expect(identical(vm.plan, changed), isTrue);
        expect(vm.hasError, isFalse);
      });
    });

    test('an Ångra that cannot be saved says the week could not be saved and '
        'leaves the week as the suggestion made it', () async {
      await onThursday(() async {
        vm.adoptPlan(planned());
        final rewind = await act(WeekAction.replan, _pool(12));
        final published = vm.plan;
        repo.saveError = Exception('permission-denied');

        expect(await vm.rewindWeek(rewind!), isFalse);

        expect(identical(vm.plan, published), isTrue);
        expect(vm.error, AppLocale.current.weeklyMenuSaveFailed);
      });
    });
  });

  test('a save that fails says the same thing whether the week was filled '
      'in or planned again', () async {
    await onThursday(() async {
      final errors = <WeekAction, String?>{};
      for (final action in [WeekAction.fillRest, WeekAction.replan]) {
        vm.adoptPlan(_thursdayWeek());
        repo.saveError = Exception('permission-denied');
        await act(action, _pool(12));
        errors[action] = vm.error;
        repo.saveError = null;
        vm.clearError();
      }

      expect(repo.saves, isEmpty, reason: 'nothing reached the store');
      expect(
        errors[WeekAction.fillRest],
        AppLocale.current.weeklyMenuSaveFailed,
      );
      expect(errors[WeekAction.replan], AppLocale.current.weeklyMenuSaveFailed);
    });
  });

  group('the shopping list follows the week', () {
    // The suggestion is handed in whole here: what is measured is how the
    // saves reach the list, not what the generator picks.
    final generated = {'middag': _pool(12).skip(3).take(4).toList()};

    void run(Duration undoAfter, void Function(List<int>, FakeAsync) check) {
      fakeAsync((async) {
        final synced = <int>[];
        final follower = WeekListFollower(
          savedWeeks: service.savedWeeks,
          sync: (_) async => synced.add(repo.stored!.entries.length),
        );
        vm.adoptPlan(_thursdayWeek());
        WeekRewind? rewind;
        vm.applyGeneratedMenu(
          generated,
          now: _thursday,
          replaceExisting: true,
          onPublished: (_, base) => rewind = WeekRewind(
            before: base!,
            publishedRevId: vm.plan!.revId,
          ),
        );
        async.flushMicrotasks();
        expect(vm.plan!.entries, hasLength(7), reason: 'premise');
        async.elapse(undoAfter);
        vm.rewindWeek(rewind!);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 3));
        check(synced, async);
        follower.dispose();
        async.flushMicrotasks();
      }, initialTime: _thursday);
    }

    test('Planera om and Ångra within 2 s give one list update, with the '
        'week as it was', () {
      run(const Duration(seconds: 1), (synced, _) {
        expect(synced, [3]);
      });
    });

    test('Ångra after 3 s gives two, the last with the week as it was', () {
      run(const Duration(seconds: 3), (synced, _) {
        expect(synced, [7, 3]);
      });
    });
  });
}
