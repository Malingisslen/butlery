/// Brickan C (Malin 2026-12-07): what one dish in the overflow tray can do.
///
/// Pins:
/// - "Släng" takes only that dish out, and Ångra puts it back where it was,
///   also after another dish has left the tray since;
/// - "Lägg i vecka N" for one dish distributes only that dish, keeps the
///   rest of the tray and its offer of next week, and writes nothing when
///   the dish found no place there;
/// - "Ersätt" puts the tray dish in the week dish's place in one save and the
///   week dish in the tray, only when it passes the allergen-safe pool;
///   Ångra and a refused save both put the week and the tray back.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = DateTime(2026, 4, 13);
final _nextMonday = DateTime(2026, 4, 20);

/// The Wednesday of [_monday]'s week, so next week is still ahead.
final _wednesday = DateTime(2026, 4, 15, 12);

void wedTest(String name, Future<void> Function() body) =>
    test(name, () => withClock(Clock.fixed(_wednesday), body));

WeeklyMenuPlan _plan(DateTime weekStart, [List<WeeklyMenuPlanEntry>? e]) {
  final ws = IsoWeekUtils.weekStartOf(weekStart);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor('malin', ws),
    userId: 'malin',
    weekStartDate: ws,
    entries: e ?? const [],
    createdAt: DateTime(2026, 4, 1),
    updatedAt: DateTime(2026, 4, 1),
  );
}

WeeklyMenuPlanEntry _entry(String id, DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: 'Rätt $recipeId',
    );

Recipe _recipe(String id, String title) =>
    RecipeFactory.build(id: id, title: title);

void main() {
  // The plan edits are pure; neither collaborator is called.
  final real = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );
  late _MockService service;
  late _MockRecipes recipes;
  final vms = <WeeklyMenuPlanViewModel>[];

  final placed = [
    _entry('e-3', DayOfWeek.wed, 'p3'),
    _entry('e-4', DayOfWeek.thu, 'p4'),
  ];
  final pannkaka = _recipe('o1', 'Ugnspannkaka');
  final soppa = _recipe('o2', 'Ärtsoppa');
  final tacos = _recipe('p4', 'Tacos');

  Future<WeeklyMenuPlanViewModel> generated({
    Future<List<Recipe>> Function()? safePool,
  }) async {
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
        plan: _plan(_monday, placed),
        overflow: [pannkaka, soppa],
        overflowMealTypes: const {'o1': 'middag', 'o2': 'middag'},
        overflowReason: WeeklyMenuOverflowReason(weekStart: _monday),
      ),
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      safePool: safePool,
    );
    vms.add(vm);
    await vm.loadWeek(_monday);
    await vm.applyGeneratedMenu({
      'middag': [pannkaka, soppa],
    });
    await pumpEventQueue();
    return vm;
  }

  void stubNextWeek({List<Recipe> rest = const []}) {
    when(() => service.readWeek(_nextMonday)).thenAnswer(
      (_) async =>
          WeeklyMenuPlanRead(plan: _plan(_nextMonday), readFailed: false),
    );
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: _nextMonday,
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
      ),
    ).thenReturn(
      WeeklyMenuDistributionResult(
        plan: rest.isEmpty
            ? _plan(_nextMonday, [_entry('n-1', DayOfWeek.mon, 'o2')])
            : _plan(_nextMonday),
        overflow: rest,
      ),
    );
  }

  WeeklyMenuPlanEntry entryAt(WeeklyMenuPlanViewModel vm, String id) =>
      vm.plan!.entries.singleWhere((e) => e.id == id);

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn('malin');
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: _plan(_monday), readFailed: false),
    );
    // The pure edit is the real service's, so its "Bytt från" is in play.
    when(
      () => service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
        variants: any(named: 'variants'),
      ),
    ).thenAnswer(
      (inv) => real.replaceEntryRecipe(
        plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
        entryId: inv.namedArguments[#entryId] as String,
        recipeId: inv.namedArguments[#recipeId] as String,
        recipeTitle: inv.namedArguments[#recipeTitle] as String,
        recipeImageUrl: inv.namedArguments[#recipeImageUrl] as String?,
        variants: inv.namedArguments[#variants] as List<EntryVariant>,
      ),
    );
    when(() => recipes.getRecipeById('o1')).thenReturn(pannkaka);
    when(() => recipes.getRecipeById('o2')).thenReturn(soppa);
    when(() => recipes.getRecipeById('p4')).thenReturn(tacos);
  });

  tearDown(() {
    for (final vm in vms) {
      if (!vm.isDisposed) vm.dispose();
    }
    vms.clear();
  });

  group('Släng one dish', () {
    wedTest('takes only that dish out, and Ångra puts it back', () async {
      final vm = await generated();

      final dropped = vm.dropTrayDish('o1')!;
      expect(vm.overflow.map((r) => r.id), ['o2']);
      expect(dropped.recipe.title, 'Ugnspannkaka');

      expect(vm.undoDropTrayDish(dropped), isTrue);
      expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
    });

    wedTest('Ångra still works after another dish left the tray', () async {
      final vm = await generated();

      final first = vm.dropTrayDish('o1')!;
      vm.dropTrayDish('o2');
      expect(vm.hasOverflow, isFalse);

      expect(vm.undoDropTrayDish(first), isTrue);
      expect(vm.overflow.map((r) => r.id), ['o1']);
    });

    wedTest('the last dish dropped hides the tray until Ångra', () async {
      final vm = await generated();
      vm.dropTrayDish('o2');

      final last = vm.dropTrayDish('o1')!;
      expect(vm.hasOverflow, isFalse);
      expect(vm.undoDropTrayDish(last), isTrue);
      expect(vm.overflow.map((r) => r.id), ['o1']);
      expect(vm.overflowReason!.weekStart, _monday);
    });

    wedTest('a new generation is not overwritten by an old Ångra', () async {
      final vm = await generated();
      final dropped = vm.dropTrayDish('o1')!;

      vm.discardOverflow();
      await vm.applyGeneratedMenu({
        'middag': [pannkaka, soppa],
      });

      // The new tray loses the same dish, so only the lineage tells them
      // apart.
      vm.dropTrayDish('o1');

      expect(vm.undoDropTrayDish(dropped), isFalse);
      expect(vm.overflow.map((r) => r.id), ['o2']);
    });
  });

  group('Lägg i vecka N for one dish', () {
    wedTest('distributes only that dish and keeps the rest offered', () async {
      final vm = await generated();
      stubNextWeek();

      final moved = await vm.placeOverflowInNextWeek(recipeId: 'o2');

      expect(moved, 1);
      expect(vm.overflow.map((r) => r.id), ['o1']);
      expect(vm.canPlaceOverflowInNextWeek, isTrue);
      final generatedArg =
          verify(
                () => service.distributeFromGeneratedMenu(
                  generated: captureAny(named: 'generated'),
                  weekStart: _nextMonday,
                  existing: any(named: 'existing'),
                  now: any(named: 'now'),
                  dayPins: any(named: 'dayPins'),
                ),
              ).captured.single
              as Map<String, List<Recipe>>;
      expect(generatedArg['middag']!.map((r) => r.id), ['o2']);
      verify(
        () => service.saveRevision(
          any(
            that: isA<WeeklyMenuPlan>().having(
              (p) => p.weekStartDate,
              'week',
              _nextMonday,
            ),
          ),
          previous: any(named: 'previous'),
        ),
      ).called(1);
    });

    wedTest(
      'a dish with no place there stays, and nothing is written',
      () async {
        final vm = await generated();
        stubNextWeek(rest: [soppa]);
        clearInteractions(service);

        expect(await vm.placeOverflowInNextWeek(recipeId: 'o2'), 0);
        expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
        expect(vm.canPlaceOverflowInNextWeek, isTrue);
        verifyNever(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        );
      },
    );

    wedTest('a refused save puts the dish back in its place', () async {
      final vm = await generated();
      stubNextWeek();
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(Exception('denied'));

      expect(await vm.placeOverflowInNextWeek(recipeId: 'o2'), isNull);
      expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
      expect(vm.error, isNotNull);
    });

    wedTest('a dish that is not in the tray does nothing', () async {
      final vm = await generated();
      clearInteractions(service);

      expect(await vm.placeOverflowInNextWeek(recipeId: 'nope'), isNull);
      verifyNever(() => service.readWeek(_nextMonday));
    });
  });

  group('Ersätt en rätt i veckan', () {
    wedTest('the tray dish takes the place and the week dish goes to the '
        'tray', () async {
      final vm = await generated();
      final thursday = entryAt(vm, 'e-4');

      final replaced = await vm.replaceWithTrayDish(
        entry: thursday,
        recipe: pannkaka,
      );

      expect(replaced, isNotNull);
      expect(replaced!.displacedToTray, isTrue);
      expect(entryAt(vm, 'e-4').recipeId, 'o1');
      expect(vm.overflow.map((r) => r.id), ['o2', 'p4']);
      expect(vm.overflowSlotOf(tacos), MealSlot.middag);
      expect(vm.overflowDisplacedTitle, 'Tacos');
      // One dish out, one in: the count stands.
      expect(vm.overflowPlacedCount, 2);
      verify(
        () => service.saveRevision(
          any(
            that: isA<WeeklyMenuPlan>().having(
              (p) => p.entries.singleWhere((e) => e.id == 'e-4').recipeId,
              'thursday',
              'o1',
            ),
          ),
          previous: any(named: 'previous'),
        ),
      ).called(1);
    });

    wedTest(
      'Ångra after another tray dish left brings the tray dish back',
      () async {
        final vm = await generated();
        final replaced = (await vm.replaceWithTrayDish(
          entry: entryAt(vm, 'e-4'),
          recipe: pannkaka,
        ))!;
        expect(vm.overflow.map((r) => r.id), ['o2', 'p4']);

        // The tray changes inside the Ångra window.
        vm.dropTrayDish('o2');

        expect(await vm.undoReplaceWithTrayDish(replaced), isTrue);
        expect(vm.overflow.map((r) => r.id), ['o1']);
        expect(entryAt(vm, 'e-4').recipeId, 'p4');
      },
    );

    wedTest(
      'Ångra gives the week its dish back and the tray its dish',
      () async {
        final vm = await generated();
        final replaced = (await vm.replaceWithTrayDish(
          entry: entryAt(vm, 'e-4'),
          recipe: pannkaka,
        ))!;

        expect(await vm.undoReplaceWithTrayDish(replaced), isTrue);

        expect(entryAt(vm, 'e-4').recipeId, 'p4');
        expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
        expect(vm.overflowDisplacedTitle, isNull);
      },
    );

    wedTest('Ångra brings the week dish back with its swaps', () async {
      final vm = await generated();
      const swap = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: 'h',
        chosen: '2 dl havregrädde',
      );

      final replaced = (await vm.replaceWithTrayDish(
        entry: entryAt(vm, 'e-4').copyWith(variants: const [swap]),
        recipe: pannkaka,
      ))!;
      expect(entryAt(vm, 'e-4').variants, isEmpty, reason: 'premise');
      await vm.undoReplaceWithTrayDish(replaced);

      expect(entryAt(vm, 'e-4').variants, const [swap]);
    });

    wedTest('a refused save puts the week and the tray back', () async {
      final vm = await generated();
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenThrow(Exception('denied'));

      final replaced = await vm.replaceWithTrayDish(
        entry: entryAt(vm, 'e-4'),
        recipe: pannkaka,
      );

      expect(replaced, isNull);
      expect(entryAt(vm, 'e-4').recipeId, 'p4');
      expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
      expect(vm.error, isNotNull);
    });

    wedTest('a week dish outside the allergen-safe pool does not go to the '
        'tray', () async {
      // The pool holds the tray dishes but not Tacos.
      final vm = await generated(safePool: () async => [pannkaka, soppa]);

      final replaced = await vm.replaceWithTrayDish(
        entry: entryAt(vm, 'e-4'),
        recipe: pannkaka,
      );

      expect(replaced!.displacedToTray, isFalse);
      expect(entryAt(vm, 'e-4').recipeId, 'o1');
      expect(vm.overflow.map((r) => r.id), ['o2']);
      expect(vm.overflowDisplacedTitle, isNull);

      expect(await vm.undoReplaceWithTrayDish(replaced), isTrue);
      expect(entryAt(vm, 'e-4').recipeId, 'p4');
      expect(vm.overflow.map((r) => r.id), ['o1', 'o2']);
    });

    wedTest('a tray replace leaves no Bytt från on the entry, so Byt '
        'tillbaka cannot place the tray dish twice', () async {
      final vm = await generated();

      final replaced = await vm.replaceWithTrayDish(
        entry: entryAt(vm, 'e-4'),
        recipe: pannkaka,
      );

      expect(vm.overflow.map((r) => r.id), contains('p4'));
      final thursday = entryAt(vm, 'e-4');
      expect(thursday.previousRecipeId, isNull);
      expect(thursday.previousRecipeTitle, isNull);
      final saved =
          verify(
                () => service.saveRevision(
                  captureAny(),
                  previous: any(named: 'previous'),
                ),
              ).captured.last
              as WeeklyMenuPlan;
      final savedThursday = saved.entries.singleWhere((e) => e.id == 'e-4');
      expect(savedThursday.previousRecipeId, isNull);
      expect(savedThursday.previousRecipeTitle, isNull);

      // Ångra leaves none either.
      expect(await vm.undoReplaceWithTrayDish(replaced!), isTrue);
      expect(entryAt(vm, 'e-4').previousRecipeId, isNull);
    });

    wedTest(
      'a tray replace clears an earlier Bytt från on the entry',
      () async {
        final vm = await generated();
        // A plain Byt rätt first marks Thursday as swapped from Tacos.
        expect(
          await vm.replaceEntryRecipe(
            entryId: 'e-4',
            recipeId: 'o9',
            recipeTitle: 'Pasta',
          ),
          isTrue,
        );
        expect(entryAt(vm, 'e-4').previousRecipeId, 'p4');

        await vm.replaceWithTrayDish(entry: entryAt(vm, 'e-4'), recipe: soppa);

        expect(entryAt(vm, 'e-4').recipeId, 'o2');
        expect(entryAt(vm, 'e-4').previousRecipeId, isNull);
        expect(entryAt(vm, 'e-4').previousRecipeTitle, isNull);
      },
    );

    wedTest(
      'a dish the recipe list does not know stays out of the tray',
      () async {
        final vm = await generated();

        // p3 has no stub, so the recipe list answers null for it.
        final replaced = await vm.replaceWithTrayDish(
          entry: entryAt(vm, 'e-3'),
          recipe: soppa,
        );

        expect(replaced!.displacedToTray, isFalse);
        expect(vm.overflow.map((r) => r.id), ['o1']);
      },
    );
  });
}
