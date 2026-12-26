// BUT-2486 part 6: applying a suggested week places fridge and freezer boxes
// as lunchboxes on the weekdays the user chose, and saves the week together
// with the one it replaces so the boxes are taken in the same batch.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';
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

// Monday of the week the tests build; "now" is that morning, so every other
// weekday is still ahead.
final _weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
final _now = DateTime(2026, 4, 13, 9);

WeeklyMenuPlan _plan({
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
  List<WeeklyMenuPlanEntry> entries = const [],
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u-1', _weekStart),
  userId: 'u-1',
  weekStartDate: _weekStart,
  entries: entries,
  lunchboxes: lunchboxes,
  createdAt: DateTime(2026, 4, 12),
  updatedAt: DateTime(2026, 4, 12),
);

const _gluten = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

Recipe _recipe(
  String id, {
  Set<String> tags = const {},
  TriState gluten = TriState.free,
}) {
  final base = RecipeFactory.build(id: id, title: id);
  return base.copyWith(
    tagResult: TagResult(
      tags: tags,
      allergenStatus: {'gluten': gluten},
      dietaryStatus: const {},
      coverage: 1.0,
      generatedAt: DateTime(2026),
      generatorVersion: kTagGeneratorVersion,
    ),
  );
}

MealBox _box({String id = 'box-1', int count = 1}) => MealBox(
  id: id,
  recipeId: 'r-box',
  recipeTitle: 'Lasagne',
  location: MealBoxLocation.fridge,
  storedOn: DateTime(2026, 4, 13),
  count: count,
);

void main() {
  late _MockService service;
  late _MockRecipes recipes;
  late StreamController<String?> weekWrites;
  late StreamController<LateWeekConflict> lateConflicts;
  late StreamController<RecipeServiceState> recipeStates;
  late WeeklyMenuPlanViewModel vm;
  late int boxReads;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
  });

  Future<void> build({
    required Map<BoxSlot, Lunchbox> lunchboxes,
    List<MealBox>? boxes,
    bool cleanRecipe = true,
    List<WeeklyMenuPlanEntry> middagar = const [],
    Map<String, Recipe> middagRecipes = const {},
    UserAllergenPreferences prefs = UserAllergenPreferences.none,
    bool prefsFail = false,
    List<WeeklyMenuPlanEntry> entries = const [],
  }) async {
    final week = _plan(lunchboxes: lunchboxes, entries: entries);
    when(
      () => service.readWeek(any()),
    ).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    // The distribution is the service's own job; here it hands back the week
    // the view model built it on, so what the boxes did to it stays visible.
    when(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: any(named: 'weekStart'),
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
        dinnerDays: any(named: 'dinnerDays'),
      ),
    ).thenAnswer(
      (i) => WeeklyMenuDistributionResult(
        plan: (i.namedArguments[#existing] as WeeklyMenuPlan).copyWith(
          entries: middagar,
        ),
        overflow: const [],
      ),
    );
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    if (cleanRecipe) {
      when(
        () => recipes.getRecipeById('r-box'),
      ).thenReturn(RecipeFactory.build(id: 'r-box', title: 'Lasagne'));
    }
    middagRecipes.forEach((id, r) {
      when(() => recipes.getRecipeById(id)).thenReturn(r);
    });
    boxReads = 0;
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      stockLunchFill: StockLunchFill(
        enabled: () => true,
        readBoxes: () async {
          boxReads++;
          return boxes ?? [_box()];
        },
        householdPrefs: () async =>
            prefsFail ? throw Exception('no household') : prefs,
      ),
    );
    await vm.loadWeek(week.weekStartDate);
    vm.clearError();
  }

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    weekWrites = StreamController<String?>.broadcast();
    lateConflicts = StreamController.broadcast();
    recipeStates = StreamController<RecipeServiceState>.broadcast();
    when(() => service.weekWrites).thenAnswer((_) => weekWrites.stream);
    when(() => service.lateConflicts).thenAnswer((_) => lateConflicts.stream);
    when(() => recipes.stateStream).thenAnswer((_) => recipeStates.stream);
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
  });

  tearDown(() async {
    vm.dispose();
    await weekWrites.close();
    await lateConflicts.close();
    await recipeStates.close();
  });

  ({WeeklyMenuPlan saved, WeeklyMenuPlan? previous}) savedWeek() {
    final captured = verify(
      () => service.saveRevision(
        captureAny(),
        previous: captureAny(named: 'previous'),
      ),
    ).captured;
    return (
      saved: captured[0] as WeeklyMenuPlan,
      previous: captured[1] as WeeklyMenuPlan?,
    );
  }

  test('a box from the fridge becomes the lunchbox on a chosen day, is '
      'marked new, counted, and saved with the week it replaces', () async {
    await build(lunchboxes: const {});

    final placed = await vm.applyGeneratedMenu(
      const {},
      now: _now,
      lunchboxDays: {DayOfWeek.wed},
    );

    expect(placed, isNotNull);
    expect(boxReads, 1);
    final save = savedWeek();
    final lunch = save.saved.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)];
    expect(lunch?.mealBoxId, 'box-1');
    expect(lunch?.recipeId, 'r-box');
    expect(lunch?.isFromStock, isTrue);
    expect(save.saved.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.wed)]);
    expect(
      vm.plan?.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]?.mealBoxId,
      'box-1',
    );
    expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.wed), isTrue);
    expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.thu), isFalse);
    expect(vm.lastStockLunchCount, 1);
    expect(vm.lastStockLunchReadFailed, isFalse);
    expect(
      save.previous,
      isNotNull,
      reason: 'the take is written in the batch only against the replaced week',
    );
    expect(save.previous!.weekStartDate, save.saved.weekStartDate);
    expect(save.previous!.lunchboxes, isEmpty);
  });

  test('a lunchbox already on a chosen day is kept as it was, and the box '
      'goes to the next open chosen day', () async {
    const mine = Lunchbox(
      source: LunchboxSource.prepDay,
      recipeId: 'r-mine',
      recipeTitle: 'Min låda',
      portions: 2,
    );
    await build(lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): mine});

    await vm.applyGeneratedMenu(
      const {},
      now: _now,
      lunchboxDays: {DayOfWeek.wed, DayOfWeek.thu},
    );

    final lunchboxes = savedWeek().saved.lunchboxes;
    expect(lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]?.toMap(), mine.toMap());
    expect(lunchboxes[BoxSlots.lunch(DayOfWeek.thu)]?.mealBoxId, 'box-1');
    expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.wed), isFalse);
    expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.thu), isTrue);
    expect(vm.lastStockLunchCount, 1);
  });

  test('no chosen days places nothing and reads no boxes', () async {
    await build(lunchboxes: const {});

    await vm.applyGeneratedMenu(const {}, now: _now);

    expect(boxReads, 0);
    expect(savedWeek().saved.lunchboxes, isEmpty);
    expect(vm.lastStockLunchCount, 0);
  });

  test('a box whose recipe is not loaded is left out, so the week still '
      'saves without it', () async {
    await build(lunchboxes: const {}, cleanRecipe: false);

    final placed = await vm.applyGeneratedMenu(
      const {},
      now: _now,
      lunchboxDays: {DayOfWeek.wed},
    );

    expect(placed, isNotNull);
    expect(boxReads, 1, reason: 'the boxes were read; the recipe stopped it');
    expect(savedWeek().saved.lunchboxes, isEmpty);
    expect(vm.lastStockLunchCount, 0);
  });

  test('a refused save takes the placed boxes back off the screen', () async {
    await build(lunchboxes: const {});
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenThrow(Exception('denied'));

    final placed = await vm.applyGeneratedMenu(
      const {},
      now: _now,
      lunchboxDays: {DayOfWeek.wed},
    );

    expect(placed, isNull);
    expect(vm.plan?.lunchboxes, isEmpty);
    expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.wed), isFalse);
    expect(vm.lastStockLunchCount, 0);
  });

  test('the usual week\'s middag days reach the placement (step 3d)', () async {
    await build(lunchboxes: const {});

    await vm.applyGeneratedMenu(
      const {},
      now: _now,
      parsedRequest: const ParsedMenuRequest(
        slotRequests: [],
        globalAllergenAvoid: {},
        globalDietaryRequire: {},
        dayPins: [],
        dinnerDays: {3},
        trace: ExtractionTrace(),
        rawPrompt: '',
      ),
    );

    final captured = verify(
      () => service.distributeFromGeneratedMenu(
        generated: any(named: 'generated'),
        weekStart: any(named: 'weekStart'),
        existing: any(named: 'existing'),
        now: any(named: 'now'),
        dayPins: any(named: 'dayPins'),
        dinnerDays: captureAny(named: 'dinnerDays'),
      ),
    ).captured;
    expect(captured.single, {3});
  });

  group('leftovers from the suggested week (step 3c)', () {
    WeeklyMenuPlanEntry middag(DayOfWeek day, String recipeId) =>
        WeeklyMenuPlanEntry.create(
          day: day,
          slot: MealSlot.middag,
          recipeId: recipeId,
          recipeTitle: recipeId,
        );

    test('the box covers the first chosen day and the next gets leftovers '
        'from the middag the day before', () async {
      await build(
        lunchboxes: const {},
        middagar: [middag(DayOfWeek.wed, 'stew')],
        middagRecipes: {
          'stew': _recipe('stew', tags: {'meal-prep'}),
        },
      );

      await vm.applyGeneratedMenu(
        const {},
        now: _now,
        lunchboxDays: {DayOfWeek.wed, DayOfWeek.thu},
      );

      final lunchboxes = savedWeek().saved.lunchboxes;
      expect(lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]?.mealBoxId, 'box-1');
      final leftovers = lunchboxes[BoxSlots.lunch(DayOfWeek.thu)]!;
      expect(leftovers.followsMiddag, isTrue);
      expect(leftovers.fromDay, DayOfWeek.wed);
      expect(leftovers.portions, 1, reason: 'no eater count set: one portion');
      expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.thu), isTrue);
      expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.wed), isTrue);
      expect(vm.lastStockLunchCount, 1, reason: 'stock boxes only');
    });

    test('a suggestion that replaces the week\'s middagar moves a leftovers '
        'box to the nearest meal-prep middag left before its lunch', () async {
      await build(
        lunchboxes: {
          BoxSlots.lunch(DayOfWeek.thu): Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.wed,
          ),
        },
        entries: [middag(DayOfWeek.wed, 'tacos')],
        middagar: [middag(DayOfWeek.mon, 'stew')],
        middagRecipes: {
          'stew': _recipe('stew', tags: {'meal-prep'}),
        },
      );

      await vm.applyGeneratedMenu(const {}, now: _now, lunchboxDays: const {});

      final box = savedWeek().saved.lunchboxes[BoxSlots.lunch(DayOfWeek.thu)]!;
      expect(box.fromDay, DayOfWeek.mon);
      expect(vm.lastLunchboxChange?.newSource, {
        BoxSlots.lunch(DayOfWeek.thu): DayOfWeek.mon,
      });
    });

    test('a middag already past is never a source', () async {
      await build(
        lunchboxes: const {},
        middagar: [middag(DayOfWeek.wed, 'stew')],
        middagRecipes: {
          'stew': _recipe('stew', tags: {'meal-prep'}),
        },
      );

      await vm.applyGeneratedMenu(
        const {},
        now: DateTime(2026, 4, 16, 9),
        lunchboxDays: {DayOfWeek.thu, DayOfWeek.fri},
      );

      final lunchboxes = savedWeek().saved.lunchboxes;
      expect(
        lunchboxes.values.where((b) => b.followsMiddag),
        isEmpty,
        reason: 'wednesday was cooked before Thursday 09:00',
      );
    });

    test(
      'no leftovers are placed when the household could not be read',
      () async {
        await build(
          lunchboxes: const {},
          middagar: [middag(DayOfWeek.wed, 'stew')],
          middagRecipes: {
            'stew': _recipe('stew', tags: {'meal-prep'}),
          },
          prefsFail: true,
        );

        await vm.applyGeneratedMenu(
          const {},
          now: _now,
          lunchboxDays: {DayOfWeek.wed, DayOfWeek.thu},
        );

        expect(vm.lastStockLunchReadFailed, isTrue);
        expect(savedWeek().saved.lunchboxes, isEmpty);
        expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.thu), isFalse);
      },
    );

    test('a middag with an allergen the household avoids is not made a '
        'lunch, while the stock box proven free still is', () async {
      await build(
        lunchboxes: const {},
        cleanRecipe: false,
        middagar: [middag(DayOfWeek.wed, 'pasta')],
        middagRecipes: {
          'r-box': _recipe('r-box'),
          'pasta': _recipe(
            'pasta',
            tags: {'meal-prep'},
            gluten: TriState.contains,
          ),
        },
        prefs: _gluten,
      );

      await vm.applyGeneratedMenu(
        const {},
        now: _now,
        lunchboxDays: {DayOfWeek.wed, DayOfWeek.thu},
      );

      final lunchboxes = savedWeek().saved.lunchboxes;
      expect(lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]?.mealBoxId, 'box-1');
      expect(lunchboxes.containsKey(BoxSlots.lunch(DayOfWeek.thu)), isFalse);
      expect(vm.isLunchboxRecentlyPlaced(DayOfWeek.thu), isFalse);
    });

    test('the same middag with the allergen proven free is placed, so the '
        'refusal above is the allergen and nothing else', () async {
      await build(
        lunchboxes: const {},
        cleanRecipe: false,
        middagar: [middag(DayOfWeek.wed, 'pasta')],
        middagRecipes: {
          'r-box': _recipe('r-box'),
          'pasta': _recipe('pasta', tags: {'meal-prep'}),
        },
        prefs: _gluten,
      );

      await vm.applyGeneratedMenu(
        const {},
        now: _now,
        lunchboxDays: {DayOfWeek.wed, DayOfWeek.thu},
      );

      expect(
        savedWeek().saved.lunchboxes[BoxSlots.lunch(DayOfWeek.thu)]?.fromDay,
        DayOfWeek.wed,
      );
    });
  });
}
