/// BUT-2548 B2: Ångra after a wish for two weeks. The view model and the plan
/// service are the real ones over an in-memory store with the lineage rule of
/// `firestore.rules`; [_Repo] is the Firestore edge.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/two_week_rewind.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/user_profile_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';
import '../../../views/flows/veckomeny_flow_harness.dart'
    show MemoryPlanRepository;

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockProfile extends Mock implements OwnProfileReader {}

class _Repo extends MemoryPlanRepository {
  final List<MealBoxTake> takes = [];

  /// Held back until the test answers it, as offline.
  Completer<void>? hold;

  /// The id of the one week whose saves are refused.
  String? refusedWeek;

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) async {
    await hold?.future;
    this.takes.addAll(takes);
    await save(plan);
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    await hold?.future;
    if (plan.id == refusedWeek) throw StateError('denied');
    await super.save(plan);
  }
}

final _now = DateTime(2026, 12, 28, 9);
final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day, {
  MealSlot slot = MealSlot.middag,
  PartyCourse? course,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: 'r-$id',
  recipeTitle: id,
  course: course,
);

/// A party on Saturday with a dessert, and an open rest of the week.
WeeklyMenuPlan _before(DateTime week) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', week),
  userId: 'u1',
  weekStartDate: week,
  entries: [
    _dish('main', DayOfWeek.sat),
    _dish(
      'dessert',
      DayOfWeek.sat,
      slot: MealSlot.ovrigt,
      course: PartyCourse.dessert,
    ),
  ],
  parties: const {
    DayOfWeek.sat: {'gluten'},
  },
  eaterCounts: const {
    DayOfWeek.sat: {MealSlot.middag: 8},
  },
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
  revId: 'rev-0',
);

void main() {
  late _Repo repo;
  late WeeklyMenuPlanService service;
  late WeeklyMenuPlanViewModel vm;
  late WeekWishes wishes;
  late TwoWeekPairStore pairs;
  late List<WeekRewind> rewinds;
  late List<(WeekRewind, WeekRewindEnd)> late_;

  // The service's sign-in check reads the production locator.
  setUpAll(BaseUnitTest.setupUnitWithProductionLocator);

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<T> at<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_now), body);

  Future<List<String>> wishOf(DateTime week) =>
      const WeekWishStore().read('u1', week);

  WeeklyMenuPlan stored(DateTime week) =>
      repo.plans[IsoWeekUtils.weekIdFor('u1', week)]!;

  /// The suggestion: one more middag and a box from the freezer in each week.
  WeekRewind suggest(DateTime week) {
    final before = _before(week);
    final published = before
        .copyWith(
          entries: [...before.entries, _dish('new', DayOfWeek.mon)],
          parties: {...?before.parties, DayOfWeek.sun: const {}},
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.tue): Lunchbox.fromStock(
              MealBox(
                id: 'box-1',
                recipeId: 'r-box',
                recipeTitle: 'Lasagne',
                location: MealBoxLocation.freezer,
                storedOn: DateTime(2026, 12),
                count: 4,
              ),
            ),
          },
        )
        .nextRevision();
    repo.plans[published.id] = published;
    return WeekRewind(before: before, publishedRevId: published.revId);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repo = _Repo();
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u1');
    final profile = _MockProfile();
    when(
      () => profile.currentUserProfile,
    ).thenReturn(UserProfileFactory.build(uid: 'u1'));
    service = WeeklyMenuPlanService(repository: repo, userService: profile);
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.recipes).thenReturn(const []);
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    pairs = TwoWeekPairStore(
      await SharedPreferences.getInstance(),
      () => 'u1',
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      weekPairs: pairs,
      readDislikes: () async => const {},
    );
    wishes = WeekWishes(
      currentUserId: () => 'u1',
      loadLexicon: () async => null,
    );
    late_ = [];
    await at(() async {
      rewinds = [suggest(_first), suggest(_second)];
      for (final week in [_first, _second]) {
        await wishes.record(week, 'två veckor', adds: false);
      }
      vm.adoptPlan(stored(_first));
      await pairs.write((first: _first, householdId: null));
    });
  });

  tearDown(() => vm.dispose());

  Future<List<WeekRewindEnd>> undo({Duration? patience}) => at(
    TwoWeekRewind(
      rewinds: rewinds,
      planVm: vm,
      service: service,
      wishes: wishes,
      onLateRefusal: (rewind, end) => late_.add((rewind, end)),
      savePatience: patience ?? const Duration(seconds: 2),
    ).undo,
  );

  void expectBefore(DateTime week) {
    final plan = stored(week);
    expect(plan.entries.map((e) => e.id), ['main', 'dessert']);
    expect(plan.entries.last.course, PartyCourse.dessert);
    expect(plan.entries.last.meal, MealSlot.middag);
    expect(plan.parties, {
      DayOfWeek.sat: {'gluten'},
    });
    expect(plan.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 8);
    expect(plan.lunchboxes, isEmpty);
  }

  test('both weeks come back whole, parties and their dishes too, and the '
      'boxes go back to the freezer', () async {
    expect(await undo(), [WeekRewindEnd.restored, WeekRewindEnd.restored]);

    expectBefore(_first);
    expectBefore(_second);
    expect(repo.saves, hasLength(2));
    expect(vm.plan!.entries, hasLength(2), reason: 'the week on screen');
    expect(
      repo.takes.map((t) => (t.boxId, t.portions)),
      [('box-1', null), ('box-1', null)],
      reason: 'each week gives its box back',
    );
    expect(await wishOf(_first), isEmpty);
    expect(await wishOf(_second), isEmpty);
    expect(await at(() async => pairs.read()), isNull);
  });

  test('a week that was not planned at all is emptied', () async {
    final empty = WeeklyMenuPlan(
      id: rewinds.last.before.id,
      userId: 'u1',
      weekStartDate: _second,
      entries: const [],
      createdAt: rewinds.last.before.createdAt,
      updatedAt: rewinds.last.before.updatedAt,
    );
    rewinds.last = WeekRewind(
      before: empty,
      publishedRevId: rewinds.last.publishedRevId,
    );
    await undo();

    expect(stored(_second).entries, isEmpty);
    expect(stored(_second).lunchboxes, isEmpty);
    expect(stored(_second).parties, isEmpty);
  });

  test(
    'a week changed after the suggestion stays, the other comes back',
    () async {
      final edited = stored(_second)
          .copyWith(
            entries: [...stored(_second).entries, _dish('own', DayOfWeek.wed)],
          )
          .nextRevision();
      repo.plans[edited.id] = edited;

      expect(await undo(), [WeekRewindEnd.restored, WeekRewindEnd.changed]);

      expectBefore(_first);
      expect(stored(_second), same(edited));
      expect(await wishOf(_first), isEmpty);
      expect(await wishOf(_second), ['två veckor']);
      expect(
        await at(() async => pairs.read()),
        isNull,
        reason: 'one week back is enough',
      );
    },
  );

  test(
    'a change to the week on screen keeps that one, not the other',
    () async {
      final edited = stored(_first).copyWith(entries: const []).nextRevision();
      repo.plans[edited.id] = edited;
      vm.adoptPlan(edited);

      expect(await undo(), [WeekRewindEnd.changed, WeekRewindEnd.restored]);
      expect(stored(_first), same(edited));
      expectBefore(_second);
    },
  );

  test('with another week on screen both are read and put back', () async {
    vm.adoptPlan(_before(DateTime(2027, 2)));

    expect(await undo(), [WeekRewindEnd.restored, WeekRewindEnd.restored]);
    expectBefore(_first);
    expectBefore(_second);
  });

  test('a week that cannot be read stays and is called failed', () async {
    final before = stored(_second);
    repo.fetchError = StateError('unreachable');

    expect(await undo(), [WeekRewindEnd.restored, WeekRewindEnd.failed]);
    expect(stored(_second), same(before));
  });

  test('refused saves leave both weeks and the wish, and no error in place '
      'of the calendar', () async {
    repo.saveError = StateError('denied');

    expect(await undo(), [WeekRewindEnd.failed, WeekRewindEnd.failed]);
    expect(stored(_first).entries, hasLength(3));
    expect(stored(_second).entries, hasLength(3));
    expect(vm.error, isNull);
    expect(vm.plan!.entries, hasLength(3), reason: 'back on screen');
    expect(await at(() async => pairs.read()?.first), _first);
    expect(await wishOf(_first), ['två veckor']);
  });

  group('while the suggestion’s save of the second week is unanswered', () {
    Future<List<WeekRewindEnd>> undoDuring(
      Future<WeekPassEnd> save, {
      Duration patience = const Duration(seconds: 2),
    }) => at(
      TwoWeekRewind(
        rewinds: rewinds,
        planVm: vm,
        service: service,
        wishes: wishes,
        unsaved: save,
        savePatience: patience,
      ).undo,
    );

    test('the week is not judged until it lands', () async {
      final published = stored(_second);
      repo.plans[published.id] = rewinds.last.before;
      final save = Completer<WeekPassEnd>();
      final ends = undoDuring(save.future);
      await pumpEventQueue();
      repo.plans[published.id] = published;
      save.complete(WeekPassEnd.placed);

      expect(await ends, everyElement(WeekRewindEnd.restored));
      expectBefore(_second);
    });

    test('a refusal leaves it as before, with nothing to save', () async {
      repo.plans[rewinds.last.before.id] = rewinds.last.before;
      final ends = await undoDuring(Future.value(WeekPassEnd.notPlaced));

      expect(ends, everyElement(WeekRewindEnd.restored));
      expect(stored(_second), same(rewinds.last.before));
      expect(repo.saves, hasLength(1), reason: 'the first week only');
    });

    test(
      'refused because someone else saved it: it is called changed',
      () async {
        final theirs = rewinds.last.before.nextRevision();
        repo.plans[theirs.id] = theirs;
        final ends = await undoDuring(Future.value(WeekPassEnd.notPlaced));

        expect(ends.last, WeekRewindEnd.changed);
        expect(stored(_second), same(theirs));
      },
    );

    test('no answer at all does not hold Ångra', () async {
      final ends = await undoDuring(
        Completer<WeekPassEnd>().future,
        patience: const Duration(milliseconds: 10),
      );
      expect(ends, everyElement(WeekRewindEnd.restored));
      expectBefore(_second);
    });
  });

  test('a save nobody answers counts as restored, keeps the wish until it '
      'stands, and tells of a later refusal', () async {
    repo.hold = Completer<void>();

    final ends = await undo(patience: const Duration(milliseconds: 10));
    expect(ends, everyElement(WeekRewindEnd.restored));
    expect(await wishOf(_second), ['två veckor']);

    repo.saveError = StateError('denied');
    repo.hold!.complete();
    await pumpEventQueue();

    expect(late_.map((l) => l.$2), everyElement(WeekRewindEnd.failed));
    expect(
      late_.map((l) => l.$1.before.weekStartDate).toSet(),
      {_first, _second},
    );
    expect(await wishOf(_second), ['två veckor']);
  });

  group('the pair, when saves are answered after the wait,', () {
    Future<DateTime?> pair() => at(() async => pairs.read()?.first);

    test('is back once neither week could be put back', () async {
      repo.hold = Completer<void>();
      await undo(patience: const Duration(milliseconds: 10));
      expect(await pair(), isNull, reason: 'both look restored until then');

      repo.saveError = StateError('denied');
      await at(() async {
        repo.hold!.complete();
        await pumpEventQueue();
      });

      expect(stored(_first).entries, hasLength(3), reason: 'premise');
      expect(stored(_second).entries, hasLength(3), reason: 'premise');
      expect(await pair(), _first);
    });

    test('stays ended when one week was put back', () async {
      for (final refused in [_first, _second]) {
        final id = IsoWeekUtils.weekIdFor('u1', refused);
        repo.refusedWeek = id;
        repo.hold = Completer<void>();
        await undo(patience: const Duration(milliseconds: 10));
        await at(() async {
          repo.hold!.complete();
          await pumpEventQueue();
        });
        expect(late_, hasLength(1), reason: 'premise');
        expect(await pair(), isNull, reason: '$refused refused');

        repo.hold = null;
        repo.refusedWeek = null;
        late_.clear();
        await at(() async {
          rewinds = [suggest(_first), suggest(_second)];
          vm.adoptPlan(stored(_first));
          await pairs.write((first: _first, householdId: null));
        });
      }
    });

    test('is back also when the other week had been changed', () async {
      final edited = stored(_second)
          .copyWith(
            entries: [...stored(_second).entries, _dish('own', DayOfWeek.wed)],
          )
          .nextRevision();
      repo.plans[edited.id] = edited;
      repo.hold = Completer<void>();
      await undo(patience: const Duration(milliseconds: 10));
      repo.saveError = StateError('denied');
      await at(() async {
        repo.hold!.complete();
        await pumpEventQueue();
      });
      expect(await pair(), _first);
    });

    test('does not replace one filled since', () async {
      final later = DateTime(2027, 1, 11);
      repo.hold = Completer<void>();
      await undo(patience: const Duration(milliseconds: 10));
      repo.saveError = StateError('denied');
      await at(() async {
        await pairs.write((first: later, householdId: null));
        repo.hold!.complete();
        await pumpEventQueue();
      });
      expect(await pair(), later);
    });
  });

  test('a save answered late without a refusal takes the wish then', () async {
    repo.hold = Completer<void>();
    await undo(patience: const Duration(milliseconds: 10));

    repo.hold!.complete();
    await pumpEventQueue();

    expect(late_, isEmpty);
    expectBefore(_second);
    expect(await wishOf(_second), isEmpty);
  });
}
