// A suggested week placed on a household week whose save meets another
// member's save first (BUT-2561 del 2c).

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../repositories/fake_week_plan_watcher.dart';
import '../../services/menu/household_week_merge_fixtures.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

class _NoTrace extends Fake implements Trace {
  @override
  Future<void> stop() async {}
}

final _monday = DateTime(2026, 12, 7);
final _wednesday = DateTime(2026, 12, 9, 12);

void main() {
  late _MockService service;
  late _MockRecipes recipes;
  late HouseholdWeekLiveService live;
  final vms = <WeeklyMenuPlanViewModel>[];
  final pannkaka = RecipeFactory.build(id: 'o1', title: 'Ugnspannkaka');
  final placed = mergeDish('e-1', DayOfWeek.thu, MealSlot.middag, 'p1');
  final theirs = mergeWeek([
    mergeDish('t-1', DayOfWeek.fri, MealSlot.middag, 'p9'),
  ], rev: 'rev-theirs');

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    recipes = _MockRecipes();
    live = HouseholdWeekLiveService(
      watcher: FakeWeekPlanWatcher(),
      currentUserId: () => mergeMe,
      startTrace: (_) async => _NoTrace(),
      logEvent: (_, _) {},
      observeLifecycle: false,
    );
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn('hh1');
    when(() => service.readWeek(any())).thenAnswer(
      (_) async =>
          WeeklyMenuPlanRead(plan: mergeWeek(const []), readFailed: false),
    );
    when(() => recipes.getRecipeById('o1')).thenReturn(pannkaka);
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: _monday,
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
      ),
    ).thenReturn(
      WeeklyMenuDistributionResult(
        plan: mergeWeek([placed]),
        overflow: [pannkaka],
        overflowMealTypes: const {'o1': 'middag'},
        overflowReason: WeeklyMenuOverflowReason(
          weekStart: _monday,
          pastDaysSkipped: true,
        ),
      ),
    );
    // Another member saved first, and the week this save was built on is
    // not one this phone kept, so a merge can keep none of it.
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenThrow(WeekPlanConflictException(theirs));
  });

  tearDown(() {
    for (final vm in vms) {
      if (!vm.isDisposed) vm.dispose();
    }
    vms.clear();
  });

  test(
    'a merge that keeps none of the placement leaves no tray and no new-badges '
    'over the week that is on screen',
    () => withClock(Clock.fixed(_wednesday), () async {
      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: _MockShopping(),
        householdLive: live,
      );
      vms.add(vm);
      await vm.loadWeek(_monday);

      await vm.applyGeneratedMenu({
        'middag': [pannkaka],
      });
      await pumpEventQueue();

      // The other member's week is what stands.
      expect(vm.plan!.entries.map((e) => e.id), ['t-1']);
      expect(vm.hasOverflow, isFalse);
      expect(vm.isRecentlyPlaced('e-1'), isFalse);
      expect(vm.placementOrderOf('e-1'), isNull);
    }),
  );

  test(
    'on a person\'s own week only the server wrote, the placement and its '
    'tray stay (BUT-2738)',
    () => withClock(Clock.fixed(_wednesday), () async {
      WeeklyMenuPlan own(String rev, List<String> eats) => WeeklyMenuPlan(
        id: 'own_2026-W50',
        userId: mergeMe,
        weekStartDate: _monday,
        entries: const [],
        createdAt: DateTime(2026, 12),
        updatedAt: DateTime(2026, 12),
        presenceBySlot: {
          DayOfWeek.fri: {MealSlot.middag: eats},
        },
        revId: rev,
      );
      final read = own('rev-read', ['anna', 'child']);
      when(() => service.overflowTrayOwnerId).thenReturn(mergeMe);
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: read, readFailed: false),
      );
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: _monday,
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
        ),
      ).thenReturn(
        WeeklyMenuDistributionResult(
          plan: read.copyWith(entries: [placed]),
          overflow: [pannkaka],
          overflowMealTypes: const {'o1': 'middag'},
          overflowReason: WeeklyMenuOverflowReason(
            weekStart: _monday,
            pastDaysSkipped: true,
          ),
        ),
      );
      final scrubbed = own('rev-scrubbed', ['anna']);
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((inv) async {
        final sent = inv.positionalArguments.first as WeeklyMenuPlan;
        if (sent.baseRevId != scrubbed.revId) {
          throw WeekPlanConflictException(scrubbed);
        }
      });
      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: _MockShopping(),
      );
      vms.add(vm);
      final conflicts = <Object>[];
      final sub = vm.weekConflicts.listen(conflicts.add);
      addTearDown(sub.cancel);
      await vm.loadWeek(_monday);

      await vm.applyGeneratedMenu({
        'middag': [pannkaka],
      });
      await pumpEventQueue();

      expect(vm.plan!.entries.map((e) => e.id), ['e-1']);
      expect(vm.plan!.presenceBySlot[DayOfWeek.fri]![MealSlot.middag], [
        'anna',
      ]);
      expect(vm.hasOverflow, isTrue);
      expect(vm.isRecentlyPlaced('e-1'), isTrue);
      expect(conflicts, isEmpty);
    }),
  );

  // The clear and its Ångra build on an edit not yet sent, so the server's
  // clean-up is merged with them as the placement above is.
  for (final undo in [false, true]) {
    test(
      'on a person\'s own week only the server wrote, '
      '${undo ? 'Ångra of a clear keeps its tray' : 'a clear keeps its Ångra'} '
      '(BUT-2738)',
      () => withClock(Clock.fixed(_wednesday), () async {
        WeeklyMenuPlan own(String rev, List<String> eats) => WeeklyMenuPlan(
          id: 'own_2026-W50',
          userId: mergeMe,
          weekStartDate: _monday,
          entries: const [],
          createdAt: DateTime(2026, 12),
          updatedAt: DateTime(2026, 12),
          presenceBySlot: {
            DayOfWeek.fri: {MealSlot.middag: eats},
          },
          revId: rev,
        );
        final read = own('rev-read', ['anna', 'child']);
        var stored = read;
        Completer<void>? offline;
        when(() => service.overflowTrayOwnerId).thenReturn(mergeMe);
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: read, readFailed: false),
        );
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((inv) async {
          final sent = inv.positionalArguments.first as WeeklyMenuPlan;
          await offline?.future;
          if (sent.baseRevId != stored.revId) {
            throw WeekPlanConflictException(stored);
          }
          stored = sent;
        });
        when(
          () => service.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: _monday,
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(
            plan: read.copyWith(entries: [placed]),
            overflow: [pannkaka],
            overflowMealTypes: const {'o1': 'middag'},
            overflowReason: WeeklyMenuOverflowReason(
              weekStart: _monday,
              pastDaysSkipped: true,
            ),
          ),
        );
        final mine = mergeDish('mine', DayOfWeek.fri, MealSlot.lunch, 'o1');
        when(
          () => service.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenAnswer((inv) {
          final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
          return plan.copyWith(entries: [...plan.entries, mine]);
        });
        when(() => service.clearWeek(any())).thenAnswer(
          (inv) => (inv.positionalArguments.first as WeeklyMenuPlan).copyWith(
            entries: const [],
          ),
        );
        when(
          () =>
              service.restoreWeek(any(), any(), parties: any(named: 'parties')),
        ).thenAnswer(
          (inv) => (inv.positionalArguments[0] as WeeklyMenuPlan).copyWith(
            entries: inv.positionalArguments[1] as List<WeeklyMenuPlanEntry>,
          ),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipes,
          shoppingListGenerator: _MockShopping(),
        );
        vms.add(vm);
        final conflicts = <Object>[];
        final sub = vm.weekConflicts.listen(conflicts.add);
        addTearDown(sub.cancel);
        await vm.loadWeek(_monday);
        await vm.applyGeneratedMenu({
          'middag': [pannkaka],
        });
        expect(vm.hasOverflow, isTrue, reason: 'premise');

        final gate = offline = Completer<void>();
        final edit = vm.assignRecipe(
          day: DayOfWeek.fri,
          slot: MealSlot.lunch,
          recipe: pannkaka,
        );
        await pumpEventQueue();
        // The server takes "child" out while my saves are on their way.
        stored = stored
            .copyWith(
              presenceBySlot: {
                DayOfWeek.fri: {
                  MealSlot.middag: ['anna'],
                },
              },
              updatedAt: stored.updatedAt,
            )
            .nextRevision();
        final clear = vm.clearWeek();
        await pumpEventQueue();
        final back = undo ? vm.undoClearWeek() : null;
        await pumpEventQueue();
        gate.complete();
        await Future.wait([edit, clear, ?back]);
        await pumpEventQueue();

        expect(vm.plan, same(stored));
        expect(stored.presenceBySlot[DayOfWeek.fri]![MealSlot.middag], [
          'anna',
        ]);
        expect(conflicts, isEmpty);
        if (undo) {
          expect(vm.plan!.entries.map((e) => e.id), ['e-1', 'mine']);
          expect(vm.overflow.map((r) => r.id), ['o1']);
        } else {
          expect(vm.plan!.entries, isEmpty);
          expect(vm.overflow, isEmpty);
          expect(await vm.undoClearWeek(), isTrue);
        }
      }),
    );
  }
}
