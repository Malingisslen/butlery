/// BUT-2548: "Till inköpslistan" for two weeks one wish filled. The week
/// menu asks for both until they are sent, on either week, with one read of
/// the household's trips; the lists and the week store are stand-ins, the
/// trips and the pair are the app's.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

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

class _FakeMerge extends Fake implements MenuShoppingMergePreview {}

class _Trips implements HouseholdTripRepository {
  int reads = 0;
  final own = <HouseholdTrip>[];

  // Erik is away Tuesday in the second week.
  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    return [
      HouseholdTrip(
        uid: 'erik',
        from: DateTime(2027, 1, 5),
        to: DateTime(2027, 1, 5),
      ),
      ...own,
    ];
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);
final _now = DateTime(2026, 12, 29, 9);
const _receipt = MenuShoppingMergeReceipt(
  listId: 'l',
  listName: 'Inköpslista vecka 53 och 1',
  addedItemIds: ['a'],
  removedItems: [],
  previousMenuItemIds: null,
  createdList: true,
);

WeeklyMenuPlan _week(DateTime week, {int dishes = 2}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('h1', week),
  userId: 'h1',
  weekStartDate: week,
  entries: [
    for (var i = 0; i < dishes; i++)
      WeeklyMenuPlanEntry(
        id: 'e$i',
        day: DayOfWeek.values[i],
        slot: MealSlot.middag,
        recipeId: 'r$i',
        recipeTitle: 'Rätt $i',
      ),
  ],
  householdId: 'h1',
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

void main() {
  late _MockService service;
  late _MockShopping shopping;
  late _Trips trips;
  late HouseholdTripService tripService;
  late TwoWeekPairStore pairs;
  late WeeklyMenuPlanViewModel vm;
  late List<List<DateTime>> asked;
  late int dishes;
  MenuWeekOverlay? overlay;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(_FakePlan());
    registerFallbackValue(_FakeMerge());
    registerFallbackValue(ShoppingRowOrigin.plan);
    registerFallbackValue(_receipt);
  });

  MenuShoppingSource sourceOf(
    List<DateTime> weeks, {
    bool ownWeek = false,
    ShoppingRowOrigin origin = ShoppingRowOrigin.plan,
  }) => MenuShoppingSource(
    week: ([...weeks]..sort()).first,
    placements: const [],
    recipeCount: 0,
    ownWeek: ownWeek,
    origin: origin,
    sent: weeks.length < 2 ? null : SentWeeks.of(weeks, const []),
  );

  MenuShoppingMergePreview mergeOf(MenuShoppingSource source) =>
      MenuShoppingListGenerator.preview(
        source,
        const MenuShoppingPantry.read([]),
        const MenuShoppingMergeOptions(),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    shopping = _MockShopping();
    trips = _Trips();
    asked = [];
    dishes = 2;
    overlay = null;
    final recipes = _MockRecipes();
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn('h1');
    when(() => service.readWeek(any())).thenAnswer(
      (invocation) async => WeeklyMenuPlanRead(
        plan: _week(
          IsoWeekUtils.weekStartOf(
            invocation.positionalArguments.first as DateTime,
          ),
          dishes: dishes,
        ),
        readFailed: false,
      ),
    );
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    when(() => service.clearWeek(any())).thenAnswer(
      (invocation) => (invocation.positionalArguments.first as WeeklyMenuPlan)
          .copyWith(entries: const []),
    );
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(
      () => shopping.sourceForWeek(
        any(),
        ownWeek: any(named: 'ownWeek'),
        overlay: any(named: 'overlay'),
        alsoWeeks: any(named: 'alsoWeeks'),
      ),
    ).thenAnswer((invocation) async {
      final named = invocation.namedArguments;
      overlay = named[#overlay] as MenuWeekOverlay?;
      final weeks = [
        invocation.positionalArguments.first as DateTime,
        ...named[#alsoWeeks] as List<DateTime>,
      ];
      asked.add(weeks);
      return sourceOf(weeks);
    });
    when(
      () => shopping.apply(any(), targetListId: any(named: 'targetListId')),
    ).thenAnswer((_) async => _receipt);
    when(() => shopping.undo(any())).thenAnswer((_) async => true);
    pairs = TwoWeekPairStore(
      await SharedPreferences.getInstance(),
      () => 'malin',
    );
    tripService = HouseholdTripService(
      repository: trips,
      currentUserId: () => 'malin',
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
      weekPairs: pairs,
      readDislikes: () async => const {},
      householdTrips: tripService,
      tripRoster: () async => ['malin', 'erik'],
    );
  });

  tearDown(() => vm.dispose());

  void run(String name, Future<void> Function() body) => test(
    name,
    () => withClock(Clock.fixed(_now), body),
  );

  Future<void> fill([DateTime? shown]) async {
    await pairs.write((first: _first, householdId: 'h1'));
    await vm.loadWeek(shown ?? _first);
  }

  run('both weeks are asked for from either of them, and the trips are read '
      'once and laid over both', () async {
    await fill();
    await vm.shoppingSource();
    expect(asked, [
      [_first, _second],
    ]);
    expect(trips.reads, 1);
    expect(
      overlay!(_week(_second)).presentMemberIdsFor(
        DayOfWeek.tue,
        MealSlot.middag,
      ),
      ['malin'],
      reason: 'the trip is in the week that is not on screen',
    );
    expect(overlay!(_week(_first)).presenceBySlot, isEmpty);

    await vm.loadWeek(_second);
    await vm.shoppingSource();
    expect(asked.last, [_second, _first]);
  });

  run('"Min resa" sends its week alone and leaves the pair', () async {
    trips.own.add(
      HouseholdTrip(
        uid: 'malin',
        from: DateTime(2026, 12, 30),
        to: DateTime(2026, 12, 30),
      ),
    );
    when(() => service.readOwnWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan(
          id: IsoWeekUtils.weekIdFor('malin', _first),
          userId: 'malin',
          weekStartDate: _first,
          entries: const [],
          createdAt: DateTime(2026, 12),
          updatedAt: DateTime(2026, 12),
        ),
        readFailed: false,
      ),
    );
    await fill();
    // A pair of the own week's, so only "Min resa" can keep the week alone.
    await pairs.write((first: _first, householdId: null));
    await tripService.readTrips('h1');
    await vm.showWeekView(WeekPlanView.trip);
    expect(vm.onTrip, isTrue, reason: 'premise');

    await vm.shoppingSource();

    expect(asked, [
      [_first],
    ]);
    expect(pairs.read()?.first, _first);
  });

  run('a week in no pair, and one with no pair kept, goes alone', () async {
    await vm.loadWeek(_first);
    await vm.shoppingSource();
    await fill(DateTime(2027, 1, 11));
    await vm.shoppingSource();
    expect(asked, [
      [_first],
      [DateTime(2027, 1, 11)],
    ]);
  });

  run('the sheet asks about the list for both weeks', () async {
    when(
      () => shopping.listTargets(
        any(),
        ownWeek: any(named: 'ownWeek'),
        alsoWeeks: any(named: 'alsoWeeks'),
        nothingToBuy: any(named: 'nothingToBuy'),
      ),
    ).thenReturn(
      const MenuShoppingListTargets(weekList: null, newWeekListName: 'x'),
    );
    when(
      () => shopping.weekListHasRowsFrom(
        any(),
        any(),
        ownWeek: any(named: 'ownWeek'),
        alsoWeeks: any(named: 'alsoWeeks'),
        nothingToBuy: any(named: 'nothingToBuy'),
      ),
    ).thenReturn(false);
    final source = sourceOf([_second, _first]);
    vm
      ..shoppingListTargets(source)
      ..shoppingListHasRowsFrom(source);
    verify(
      () => shopping.listTargets(
        _first,
        alsoWeeks: [_second],
        nothingToBuy: true,
      ),
    ).called(1);
    verify(
      () => shopping.weekListHasRowsFrom(
        _first,
        ShoppingRowOrigin.plan,
        alsoWeeks: [_second],
        nothingToBuy: true,
      ),
    ).called(1);
  });

  run('the pair ends when it is sent, and Ångra for the send brings it '
      'back', () async {
    await fill();
    final merge = mergeOf((await vm.shoppingSource())!);
    expect(await vm.applyShoppingMerge(merge), same(_receipt));
    expect(pairs.read(), isNull);

    when(() => shopping.undo(any())).thenAnswer((_) async => false);
    await vm.undoShoppingMerge(_receipt);
    expect(pairs.read(), isNull, reason: 'the rows are still on the list');

    when(() => shopping.undo(any())).thenAnswer((_) async => true);
    await vm.undoShoppingMerge(_receipt);
    expect(pairs.read()?.first, _first);
  });

  run('a send that failed, of another week, of a live menu or on "Min resa" '
      'keeps it', () async {
    await fill();
    await vm.applyShoppingMerge(mergeOf(sourceOf([DateTime(2027, 1, 11)])));
    await vm.applyShoppingMerge(
      mergeOf(sourceOf([_first], origin: ShoppingRowOrigin.menu)),
    );
    await vm.applyShoppingMerge(mergeOf(sourceOf([_first], ownWeek: true)));
    when(
      () => shopping.apply(any(), targetListId: any(named: 'targetListId')),
    ).thenAnswer((_) async => null);
    await vm.applyShoppingMerge(mergeOf(sourceOf([_first, _second])));
    expect(pairs.read()?.first, _first);
  });

  run('a send to another list keeps the pair: nothing there says which weeks '
      'belong together', () async {
    when(
      () => shopping.apply(any(), targetListId: any(named: 'targetListId')),
    ).thenAnswer(
      (_) async => const MenuShoppingMergeReceipt(
        listId: 'coop',
        listName: 'Coop',
        addedItemIds: ['a'],
        removedItems: [],
        previousMenuItemIds: null,
        createdList: false,
        onChosenList: true,
      ),
    );
    await fill();
    await vm.applyShoppingMerge(
      mergeOf((await vm.shoppingSource())!),
      targetListId: 'coop',
    );
    expect(pairs.read()?.first, _first);
    expect(vm.pairedWeek, _second);

    await vm.shoppingSource();
    expect(asked.last, [_first, _second]);
  });

  run('"Rensa veckan" on either week ends the pair', () async {
    for (final week in [_first, _second]) {
      await fill(week);
      expect(await vm.clearWeek(), isTrue);
      expect(pairs.read(), isNull, reason: '$week');
    }
  });

  run('Ångra for "Rensa veckan" brings the pair back', () async {
    await fill();
    await vm.clearWeek();
    expect(await vm.undoClearWeek(), isTrue);
    expect(vm.plan!.entries, hasLength(2), reason: 'premise');
    expect(pairs.read()?.first, _first);
  });

  run('with no answer from the server the pair ends at once, also when the '
      'other week is on screen by then', () async {
    final answer = Completer<void>();
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) => answer.future);
    await fill();
    final clearing = vm.clearWeek();
    await pumpEventQueue();
    expect(pairs.read(), isNull);

    await vm.loadWeek(_second);
    answer.complete();
    await clearing;
    expect(pairs.read(), isNull);
  });

  run('a refused clear keeps the pair', () async {
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async => throw StateError('denied'));
    await fill();
    expect(await vm.clearWeek(), isFalse);
    expect(vm.plan!.entries, hasLength(2), reason: 'premise');
    expect(pairs.read()?.first, _first);
  });

  test('the lists read after a restart put the paired week on screen', () {
    return withClock(Clock.fixed(_now), () async {
      DateTime? sent;
      final read = Completer<void>();
      when(() => shopping.weekSentWith(any())).thenAnswer((_) => sent);
      when(() => shopping.loadListsForWeekMarks()).thenAnswer((_) async {
        await read.future;
        sent = _second;
        return true;
      });
      await vm.loadWeek(_first);
      expect(vm.pairedWeek, isNull);
      var told = 0;
      vm.addListener(() => told++);

      read.complete();
      await pumpEventQueue();

      expect(told, 1);
      expect(vm.pairedWeek, _second);
    });
  });

  group('"Behåll min" after a clear another device got ahead of', () {
    late WeekConflict conflict;

    Future<void> clearRefused() async {
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer(
        (_) async => throw WeekPlanConflictException(
          _week(_first, dishes: 1).copyWith(updatedAt: _now),
        ),
      );
      await fill();
      final told = vm.weekConflicts.first;
      expect(await vm.clearWeek(), isFalse);
      conflict = await told;
      expect(vm.plan!.entries, hasLength(1), reason: 'premise: theirs shown');
      expect(pairs.read()?.first, _first, reason: 'premise');
    }

    void answerSaves(Future<void> Function() answer) => when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) => answer());

    for (final (name, shown) in [
      ('with that week on screen', _first),
      ('with the other week on screen', _second),
    ]) {
      run('ends the pair $name', () async {
        await clearRefused();
        answerSaves(() async {});
        await vm.loadWeek(shown);
        expect(await vm.keepMine(conflict), isTrue);
        expect(pairs.read(), isNull);
      });

      run('keeps it $name when that save is refused too', () async {
        await clearRefused();
        answerSaves(() async => throw StateError('denied'));
        await vm.loadWeek(shown);
        await expectLater(vm.keepMine(conflict), throwsStateError);
        expect(pairs.read()?.first, _first);
      });
    }
  });

  run('a refused Ångra for "Rensa veckan" leaves the pair ended, and the '
      'next one brings it back', () async {
    await fill();
    await vm.clearWeek();
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async => throw StateError('denied'));
    expect(await vm.undoClearWeek(), isFalse);
    expect(vm.plan!.entries, isEmpty, reason: 'premise');
    expect(pairs.read(), isNull);

    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    expect(await vm.undoClearWeek(), isTrue);
    expect(pairs.read()?.first, _first);
  });

  run('Ångra for "Rensa veckan" leaves a pair filled since', () async {
    final later = DateTime(2027, 1, 11);
    await fill();
    await vm.clearWeek();
    await pairs.write((first: later, householdId: 'h1'));
    expect(await vm.undoClearWeek(), isTrue);
    expect(pairs.read()?.first, later);
  });

  run('Ångra for "Rensa veckan" brings the pair back also after another '
      'write to the empty week', () async {
    await fill();
    await vm.clearWeek();
    await vm.setDayPresence(DayOfWeek.mon, const ['malin']);
    expect(vm.plan!.entries, isEmpty, reason: 'premise');
    expect(vm.plan!.presenceBySlot, isNotEmpty, reason: 'premise');
    expect(pairs.read(), isNull);
    expect(await vm.undoClearWeek(), isTrue);
    expect(pairs.read()?.first, _first);
  });

  run('a dish taken off keeps the pair until it was the last', () async {
    when(
      () => service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer((invocation) {
      final plan = invocation.namedArguments[#plan] as WeeklyMenuPlan;
      final id = invocation.namedArguments[#entryId];
      return plan.copyWith(
        entries: [
          for (final dish in plan.entries)
            if (dish.id != id) dish,
        ],
      );
    });
    await fill();
    await vm.removeEntry('e0');
    expect(vm.plan!.entries, hasLength(1), reason: 'premise');
    expect(pairs.read(), isNotNull);
    await vm.removeEntry('e1');
    expect(pairs.read(), isNull);
  });

  run('a refused removal of the last dish keeps the pair', () async {
    dishes = 1;
    when(
      () => service.removeEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
      ),
    ).thenAnswer(
      (invocation) => (invocation.namedArguments[#plan] as WeeklyMenuPlan)
          .copyWith(entries: const []),
    );
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async => throw StateError('denied'));
    await fill();
    await vm.removeEntry('e0');
    verify(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).called(1);
    expect(vm.plan!.entries, hasLength(1), reason: 'premise');
    expect(pairs.read()?.first, _first);
  });

  group('a run over two weeks', () {
    WeekPlacement placed(DateTime week) => WeekPlacement(
      action: WeekAction.suggest,
      base: _week(week, dishes: 0),
      published: _week(week),
      leftovers: LeftoverOutcome.none,
    );
    const pass = MenuWeekPass(isFirst: true, firstWeekFrom: DateTime.monday);
    final pair = TwoWeekPair(
      text: 'två veckor',
      first: _first,
      passes: (first: pass, second: pass),
    );

    run('is kept when both weeks have their dishes, also those they had '
        'before', () async {
      for (final outcome in [
        TwoWeekOutcome(
          TwoWeekEnd.placed,
          pair: pair,
          first: placed(_first),
          second: placed(_second),
        ),
        TwoWeekOutcome(
          TwoWeekEnd.placed,
          pair: pair,
          second: placed(_second),
          firstWasFull: true,
        ),
        TwoWeekOutcome(
          TwoWeekEnd.placed,
          pair: pair,
          first: placed(_first),
          secondWasFull: true,
        ),
      ]) {
        vm.rememberFilledWeeks(outcome);
        await pumpEventQueue();
        expect(pairs.read(), (first: _first, householdId: 'h1'));
        pairs.forget(_first, householdId: 'h1');
      }
    });

    run('is not when only one has, or its save is refused later', () async {
      vm.rememberFilledWeeks(
        TwoWeekOutcome(TwoWeekEnd.placed, pair: pair, first: placed(_first)),
      );
      await pumpEventQueue();
      expect(pairs.read(), isNull);

      for (final (save, kept) in [
        (WeekPassEnd.placed, true),
        (WeekPassEnd.notPlaced, false),
      ]) {
        final unsaved = Completer<WeekPassEnd>();
        vm.rememberFilledWeeks(
          TwoWeekOutcome(
            TwoWeekEnd.placed,
            pair: pair,
            first: placed(_first),
            second: placed(_second),
            unsaved: unsaved.future,
          ),
        );
        await pumpEventQueue();
        expect(pairs.read(), isNotNull);
        unsaved.complete(save);
        await pumpEventQueue();
        expect(pairs.read() != null, kept);
      }
    });

    run('a late refusal does not end a newer pair of the same weeks', () async {
      final old = Completer<WeekPassEnd>();
      TwoWeekOutcome filled([Future<WeekPassEnd>? unsaved]) => TwoWeekOutcome(
        TwoWeekEnd.placed,
        pair: pair,
        first: placed(_first),
        second: placed(_second),
        unsaved: unsaved,
      );
      vm
        ..rememberFilledWeeks(filled(old.future))
        ..forgetWeekPair(_week(_first))
        ..rememberFilledWeeks(filled());
      old.complete(WeekPassEnd.notPlaced);
      await pumpEventQueue();
      expect(pairs.read()?.first, _first);
    });
  });
}
