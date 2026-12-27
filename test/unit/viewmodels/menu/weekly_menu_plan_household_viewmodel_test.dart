/// The week menu on a household week (BUT-2561 del 2b): a refused save is
/// merged rather than offered as "Behåll min", someone else's save replaces
/// the week on screen, and Ångra after "Rensa veckan" is refused only by a
/// change at a meal it cleared.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../repositories/fake_week_plan_watcher.dart';
import '../../services/menu/household_week_merge_fixtures.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockUnifiedRecipeService extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockMenuShoppingListGenerator extends Mock
    implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

class _NoTrace extends Fake implements Trace {
  @override
  Future<void> stop() async {}
}

void main() {
  setUpAll(() async {
    registerFallbackValue(_FakeWeeklyMenuPlan());
    await BaseUnitTest.setupUnit();
  });

  late _MockWeeklyMenuPlanService service;
  late _MockUnifiedRecipeService recipes;
  late StreamController<String?> weekWrites;
  late StreamController<LateWeekConflict> lateConflicts;
  late StreamController<RecipeServiceState> recipeStates;
  late FakeWeekPlanWatcher watcher;
  late HouseholdWeekLiveService live;
  late WeeklyMenuPlanViewModel viewModel;
  late List<WeeklyMenuPlan> saved;
  late List<String>? rosterNow;

  final soup = mergeDish('a', DayOfWeek.mon, MealSlot.middag, 'r1');
  final lunch = mergeDish('l', DayOfWeek.mon, MealSlot.lunch, 'r2');
  final tuesday = mergeDish('t', DayOfWeek.tue, MealSlot.middag, 'r-them');
  final week = mergeWeek([soup, lunch]);

  setUp(() async {
    service = _MockWeeklyMenuPlanService();
    recipes = _MockUnifiedRecipeService();
    weekWrites = StreamController<String?>.broadcast();
    lateConflicts = StreamController<LateWeekConflict>.broadcast();
    recipeStates = StreamController<RecipeServiceState>.broadcast();
    when(() => service.weekWrites).thenAnswer((_) => weekWrites.stream);
    when(() => service.lateConflicts).thenAnswer((_) => lateConflicts.stream);
    when(() => recipes.stateStream).thenAnswer((_) => recipeStates.stream);
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    when(() => service.clearWeek(any())).thenAnswer(
      (inv) => (inv.positionalArguments.first as WeeklyMenuPlan).copyWith(
        entries: const [],
      ),
    );
    saved = [];
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async => saved.add(inv.positionalArguments.first));

    watcher = FakeWeekPlanWatcher()..keep(week);
    live = HouseholdWeekLiveService(
      watcher: watcher,
      currentUserId: () => mergeMe,
      startTrace: (_) async => _NoTrace(),
      logEvent: (_, _) {},
      observeLifecycle: false,
    );
    viewModel = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockMenuShoppingListGenerator(),
      householdLive: live,
      tripRoster: () async => rosterNow,
    );
    rosterNow = null;
    await viewModel.loadWeek(DateTime(2026, 12, 7));
  });

  tearDown(() async {
    viewModel.dispose();
    await weekWrites.close();
    await lateConflicts.close();
    await recipeStates.close();
  });

  /// Someone else's save, built on the week on screen, reaching the listener.
  WeeklyMenuPlan theySave(List<WeeklyMenuPlanEntry> entries) {
    final theirs = viewModel.plan!.copyWith(entries: entries).nextRevision();
    watcher.keep(theirs);
    watcher.weeks.add(theirs);
    return theirs;
  }

  test('the household week on screen is watched', () {
    expect(watcher.calls, ['watch:$mergeMe']);
    expect(viewModel.plan, same(week));
  });

  test('a refused clear is merged with their save, not offered as '
      '"Behåll min"', () async {
    final conflicts = <WeekConflict>[];
    final merges = <HouseholdMerge>[];
    viewModel.weekConflicts.listen(conflicts.add);
    viewModel.householdMerges.listen(merges.add);
    final theirs = week
        .copyWith(entries: [soup, lunch, tuesday])
        .nextRevision();
    var refused = false;
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      if (!refused) {
        refused = true;
        throw WeekPlanConflictException(theirs);
      }
      saved.add(inv.positionalArguments.first);
    });

    expect(await viewModel.clearWeek(), isTrue);

    expect(saved.single.baseRevId, theirs.revId);
    expect(saved.single.entries.map(showDish), [showDish(tuesday)]);
    expect(viewModel.plan, same(saved.single));
    expect(conflicts, isEmpty);
    expect(merges.single.outcome, HouseholdMergeOutcome.merged);
    expect(viewModel.error, isNull);
  });

  test('a merge asks who lives there now, not the roster the calendar holds, '
      'so one removed since stays out (BUT-2729)', () async {
    Map<DayOfWeek, Map<MealSlot, List<String>>> eats(List<String> ids) => {
      DayOfWeek.mon: {MealSlot.middag: ids},
    };
    final ticked = theySave(
      [soup, lunch],
    ).copyWith(presenceBySlot: eats(['anna', 'bo', 'child'])).nextRevision();
    watcher.keep(ticked);
    watcher.weeks.add(ticked);
    await Future<void>.delayed(Duration.zero);
    viewModel.tripOverlay.setRoster(['anna', 'bo', 'child']);
    rosterNow = ['anna', 'bo'];
    final scrubbed = ticked
        .copyWith(presenceBySlot: eats(['anna', 'bo']))
        .nextRevision();
    var refused = false;
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      if (!refused) {
        refused = true;
        throw WeekPlanConflictException(scrubbed);
      }
      saved.add(inv.positionalArguments.first);
    });

    await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, [
      'anna',
      'child',
    ]);

    expect(saved.single.presenceBySlot, eats(['anna']));
  });

  test('someone else\'s save replaces the week and is reported', () async {
    final changes = <HouseholdWeekChange>[];
    viewModel.householdChanges.listen(changes.add);
    final theirs = theySave([soup, lunch, tuesday]);
    await Future<void>.delayed(Duration.zero);
    expect(viewModel.plan, same(theirs));
    expect(changes.single.after, same(theirs));
  });

  group('Ångra after "Rensa veckan"', () {
    test('comes back on top of a change at another meal', () async {
      await viewModel.clearWeek();
      theySave([tuesday]);
      saved.clear();

      expect(await viewModel.undoClearWeek(), isTrue);

      final dishes = viewModel.plan!.entries.map(showDish).toList()..sort();
      expect(
        dishes,
        [showDish(soup), showDish(lunch), showDish(tuesday)]..sort(),
      );
      expect(saved.single, same(viewModel.plan));
    });

    test('is refused, not merged over their dish, when a save made first '
        'filled a cleared meal', () async {
      await viewModel.clearWeek();
      clearInteractions(service);
      final cleared = viewModel.plan!;
      // The repository keeps every revision it saved as a merge base.
      watcher.keep(cleared);
      final theirs = cleared
          .copyWith(
            entries: [mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x')],
          )
          .nextRevision();
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(WeekPlanConflictException(theirs));

      expect(await viewModel.undoClearWeek(), isFalse);

      expect(viewModel.plan, same(theirs));
      expect(viewModel.error, isNull);
      expect(viewModel.takeRefusedUndo().entries.map(showDish), [
        showDish(soup),
        showDish(lunch),
      ]);
      expect(viewModel.takeRefusedUndo().entries, isEmpty);
      verify(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).called(1);
    });

    test('is refused when a cleared meal has been filled since', () async {
      await viewModel.clearWeek();
      final theirs = theySave([
        mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x'),
      ]);
      saved.clear();

      expect(await viewModel.undoClearWeek(), isFalse);

      expect(viewModel.plan, same(theirs));
      expect(saved, isEmpty);
      expect(viewModel.takeRefusedUndo().entries.map(showDish), [
        showDish(soup),
        showDish(lunch),
      ]);
    });
  });

  group('putBack', () {
    final gryta = mergeDish('x', DayOfWeek.mon, MealSlot.middag, 'r-x');

    test('lays free meals back and sends an occupied one to the tray, '
        'never over their dish', () async {
      when(
        () => recipes.getRecipeById('r1'),
      ).thenReturn(RecipeFactory.build(id: 'r1', title: 'Soppa'));
      await viewModel.clearWeek();
      final theirs = theySave([gryta]);
      saved.clear();
      expect(await viewModel.undoClearWeek(), isFalse);

      final ok = await viewModel.putBack(
        viewModel.takeRefusedUndo().entries,
        weekId: theirs.id,
      );

      expect(ok, isTrue);
      expect(saved, hasLength(1));
      expect(saved.single, same(viewModel.plan));
      expect(
        viewModel.plan!.entries.map(showDish).toList()..sort(),
        [showDish(gryta), showDish(lunch)]..sort(),
      );
      expect(viewModel.overflow.map((r) => r.id), ['r1']);
    });

    group('a party', () {
      final dessert = WeeklyMenuPlanEntry(
        id: 'd',
        day: DayOfWeek.mon,
        slot: MealSlot.ovrigt,
        recipeId: 'r-cake',
        recipeTitle: 'Tårta',
        course: PartyCourse.dessert,
      );
      const needs = {'nötter'};
      // A need ends with its day, and the fixtures' week is in the past.
      final thatMonday = Clock.fixed(DateTime(2026, 12, 7, 9));

      setUp(
        () => withClock(thatMonday, () async {
          when(() => service.clearWeek(any())).thenAnswer(
            (inv) => (inv.positionalArguments.first as WeeklyMenuPlan).copyWith(
              entries: const [],
              parties: const {},
            ),
          );
          final party = week
              .copyWith(
                entries: [soup, lunch, dessert],
                parties: {DayOfWeek.mon: needs},
              )
              .nextRevision();
          watcher.keep(party);
          watcher.weeks.add(party);
          await Future<void>.delayed(Duration.zero);
          await viewModel.clearWeek();
        }),
      );

      Future<void> putBack() async {
        final refused = viewModel.takeRefusedUndo();
        await viewModel.putBack(
          refused.entries,
          weekId: viewModel.plan!.id,
          parties: refused.parties,
        );
        final plan = viewModel.plan!;
        expect(plan.storedNeedsOn(DayOfWeek.mon), needs);
        expect(
          plan.entries.firstWhere((e) => e.id == 'd').course,
          PartyCourse.dessert,
        );
      }

      test(
        'comes back with its needs and courses when the cleared meal was '
        'filled before Ångra',
        () => withClock(thatMonday, () async {
          theySave([gryta]);
          expect(await viewModel.undoClearWeek(), isFalse);

          await putBack();
        }),
      );

      test(
        'and when their save was only met by the Ångra',
        () => withClock(thatMonday, () async {
          final cleared = viewModel.plan!;
          watcher.keep(cleared);
          final theirs = cleared.copyWith(entries: [gryta]).nextRevision();
          when(
            () => service.saveRevision(any(), previous: any(named: 'previous')),
          ).thenThrow(WeekPlanConflictException(theirs));
          expect(await viewModel.undoClearWeek(), isFalse);
          expect(viewModel.plan!.isPartyOn(DayOfWeek.mon), isFalse);
          when(
            () => service.saveRevision(any(), previous: any(named: 'previous')),
          ).thenAnswer((inv) async => saved.add(inv.positionalArguments.first));

          await putBack();
        }),
      );
    });

    test(
      'a dish whose recipe is not on this device is not shown in the tray',
      () async {
        await viewModel.clearWeek();
        final theirs = theySave([gryta]);
        expect(await viewModel.undoClearWeek(), isFalse);

        await viewModel.putBack([soup], weekId: theirs.id);

        expect(viewModel.overflow, isEmpty);
        expect(viewModel.plan!.entries.map(showDish), [showDish(gryta)]);
      },
    );

    test('leaves a dish someone moved elsewhere where they put it', () async {
      await viewModel.clearWeek();
      final moved = mergeDish('a', DayOfWeek.fri, MealSlot.middag, 'r1');
      final theirs = theySave([moved]);
      saved.clear();

      await viewModel.putBack([soup], weekId: theirs.id);

      expect(saved, isEmpty);
      expect(viewModel.plan!.entries.map(showDish), [showDish(moved)]);
      expect(viewModel.overflow, isEmpty);
    });

    test('does nothing when another week is meant', () async {
      expect(await viewModel.putBack([soup], weekId: 'other'), isFalse);
      verifyNever(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      );
    });
  });
}
