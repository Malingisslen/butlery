/// Meny-inkop step 3c through the view model: a leftovers lunchbox follows
/// the middag it is cooked from when that middag is moved or removed, and the
/// saved week (not only the screen) carries the rewritten box.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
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

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

const _fromMonday = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: DayOfWeek.mon,
  portions: 2,
);

WeeklyMenuPlan _week({
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', _monday),
  userId: 'u1',
  weekStartDate: _monday,
  entries: entries,
  lunchboxes: lunchboxes,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
);

WeeklyMenuPlanEntry _entry(DayOfWeek day, MealSlot slot, String recipeId) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

Recipe _tagged(String id, {Set<String> tags = const {}}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: const {'nötter': TriState.free},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

void main() {
  late _MockService service;
  late _MockRecipes recipes;
  late StreamController<RecipeServiceState> recipeStates;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
    registerFallbackValue(BoxSlots.lunch(DayOfWeek.mon));
    registerFallbackValue(_tagged('fallback'));
  });

  setUp(() {
    service = _MockService();
    recipes = _MockRecipes();
    recipeStates = StreamController.broadcast();
    saved = [];
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(null);
    when(() => recipes.stateStream).thenAnswer((_) => recipeStates.stream);
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
  });

  tearDown(() async {
    vm.dispose();
    await recipeStates.close();
  });

  Future<void> load(WeeklyMenuPlan week) async {
    when(
      () => service.readWeek(any()),
    ).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
    );
    await vm.loadWeek(_monday);
  }

  group('a leftovers box follows its middag', () {
    test('moving the middag to an earlier day saves the box with the new '
        'source day', () async {
      final middag = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
      await load(
        _week(
          entries: [middag],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        ),
      );
      when(
        () => service.moveEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
          toDay: any(named: 'toDay'),
          toSlot: any(named: 'toSlot'),
        ),
      ).thenAnswer((inv) {
        final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
        return plan.copyWith(
          entries: [middag.copyWith(day: DayOfWeek.tue)],
        );
      });

      await vm.moveEntry(
        entryId: middag.id,
        toDay: DayOfWeek.tue,
        toSlot: MealSlot.middag,
      );

      final box = saved.single.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!;
      expect(box.source, LunchboxSource.leftovers);
      expect(box.fromDay, DayOfWeek.tue);
      expect(box.portions, 2, reason: 'only the source day changes');
      expect(vm.lastLunchboxChange!.followed, {
        BoxSlots.lunch(DayOfWeek.wed): DayOfWeek.tue,
      });
    });

    test('removing the only middag before the lunch saves the week without '
        'the box and names the day', () async {
      final middag = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
      await load(
        _week(
          entries: [middag],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        ),
      );
      when(
        () => service.removeEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
        ),
      ).thenAnswer(
        (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
          entries: const [],
        ),
      );

      await vm.removeEntry(middag.id);

      expect(saved.single.lunchboxes, isEmpty);
      expect(vm.plan!.lunchboxes, isEmpty);
      expect(vm.lastLunchboxChange!.removed, {BoxSlots.lunch(DayOfWeek.wed)});
    });

    test(
      'a refused save puts the box back and leaves no change to tell',
      () async {
        final middag = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
        final week = _week(
          entries: [middag],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        );
        await load(week);
        when(
          () => service.removeEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
          ),
        ).thenAnswer(
          (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
            entries: const [],
          ),
        );
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(StateError('refused'));

        await vm.removeEntry(middag.id);

        expect(
          vm.plan!.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.fromDay,
          DayOfWeek.mon,
        );
        expect(vm.lastLunchboxChange, isNull);
      },
    );

    test('removing the source while a meal-prep middag sits closer saves '
        'the box on that middag', () async {
      final source = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
      final other = _entry(DayOfWeek.tue, MealSlot.middag, 'linsgryta');
      when(
        () => recipes.getRecipeById('linsgryta'),
      ).thenReturn(_tagged('linsgryta'));
      await load(
        _week(
          entries: [source, other],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        ),
      );
      when(
        () => service.removeEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
        ),
      ).thenAnswer(
        (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
          entries: [other],
        ),
      );

      await vm.removeEntry(source.id);

      expect(
        saved.single.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.fromDay,
        DayOfWeek.tue,
      );
      expect(vm.lastLunchboxChange!.newSource, {
        BoxSlots.lunch(DayOfWeek.wed): DayOfWeek.tue,
      });
      expect(vm.lastLunchboxChange!.removed, isEmpty);
    });

    test('an edit that touches no box leaves lastLunchboxChange null and '
        'the box as stored', () async {
      final middag = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
      final other = _entry(DayOfWeek.thu, MealSlot.middag, 'soup');
      await load(
        _week(
          entries: [middag, other],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        ),
      );
      when(
        () => service.removeEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
        ),
      ).thenAnswer(
        (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
          entries: [middag],
        ),
      );

      await vm.removeEntry(other.id);

      expect(
        saved.single.lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.fromDay,
        DayOfWeek.mon,
      );
      expect(vm.lastLunchboxChange, isNull);
    });

    test('a bulk move hands the service a follow step that rewrites the '
        'box against the whole move', () async {
      final middag = _entry(DayOfWeek.mon, MealSlot.middag, 'stew');
      final before = _week(
        entries: [middag],
        lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
      );
      await load(before);
      WeeklyMenuPlan Function(WeeklyMenuPlan, WeeklyMenuPlan)? adjust;
      when(
        () => service.bulkMoveEntries(
          weekStart: any(named: 'weekStart'),
          entryIds: any(named: 'entryIds'),
          toDay: any(named: 'toDay'),
          toSlot: any(named: 'toSlot'),
          adjust: any(named: 'adjust'),
        ),
      ).thenAnswer((inv) async {
        adjust =
            inv.namedArguments[#adjust]
                as WeeklyMenuPlan Function(WeeklyMenuPlan, WeeklyMenuPlan)?;
        return 1;
      });
      vm.toggleSelection(middag.id);

      await vm.bulkMoveSelected(toDay: DayOfWeek.tue, toSlot: MealSlot.middag);

      expect(adjust, isNotNull);
      final moved = before.copyWith(
        entries: [middag.copyWith(day: DayOfWeek.tue)],
      );
      expect(
        adjust!(
          before,
          moved,
        ).lunchboxes[BoxSlots.lunch(DayOfWeek.wed)]!.fromDay,
        DayOfWeek.tue,
      );
    });
  });

  group('moveLunchbox', () {
    setUp(() {
      when(
        () => service.moveBox(
          plan: any(named: 'plan'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenAnswer((inv) {
        final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
        return plan.withBoxMoved(
          inv.namedArguments[#from] as BoxSlot,
          inv.namedArguments[#to] as BoxSlot,
        );
      });
    });

    test('a box cannot land on or before the day of its middag: false, '
        'nothing saved', () async {
      await load(
        _week(
          entries: [_entry(DayOfWeek.tue, MealSlot.middag, 'stew')],
          lunchboxes: {
            BoxSlots.lunch(DayOfWeek.thu): const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.tue,
            ),
          },
        ),
      );

      expect(await vm.moveLunchbox(DayOfWeek.thu, DayOfWeek.tue), isFalse);
      expect(await vm.moveLunchbox(DayOfWeek.thu, DayOfWeek.mon), isFalse);

      expect(saved, isEmpty);
      expect(vm.plan!.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.thu)]);
    });

    test('a box moved to a later day saves there, and the lunch dish it '
        'replaced takes the day it left', () async {
      final lunch = _entry(DayOfWeek.fri, MealSlot.lunch, 'soup');
      await load(
        _week(
          entries: [_entry(DayOfWeek.mon, MealSlot.middag, 'stew'), lunch],
          lunchboxes: {BoxSlots.lunch(DayOfWeek.wed): _fromMonday},
        ),
      );

      expect(await vm.moveLunchbox(DayOfWeek.wed, DayOfWeek.fri), isTrue);

      final write = saved.single;
      expect(write.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.fri)]);
      expect(
        write.lunchboxes[BoxSlots.lunch(DayOfWeek.fri)]!.fromDay,
        DayOfWeek.mon,
      );
      final movedLunch = write.entries.firstWhere((e) => e.id == lunch.id);
      expect(movedLunch.day, DayOfWeek.wed);
    });

    test('Ångra of a box move is the move back, and puts the box and the '
        'dish it displaced exactly where they were', () async {
      final soup = _entry(DayOfWeek.thu, MealSlot.middag, 'soup');
      final from = BoxSlots.lunch(DayOfWeek.wed);
      final to = (day: DayOfWeek.thu, slot: MealSlot.middag);
      await load(
        _week(
          entries: [_entry(DayOfWeek.mon, MealSlot.middag, 'stew'), soup],
          lunchboxes: {from: _fromMonday},
        ),
      );

      expect(await vm.moveBox(from: from, to: to), isTrue);
      expect(vm.plan!.lunchboxes.keys, [to]);
      final displaced = vm.plan!.entries.firstWhere((e) => e.id == soup.id);
      expect((displaced.day, displaced.slot), (DayOfWeek.wed, MealSlot.lunch));

      expect(await vm.moveBox(from: to, to: from), isTrue);

      expect(vm.plan!.lunchboxes.keys, [from]);
      final restored = vm.plan!.entries.firstWhere((e) => e.id == soup.id);
      expect((restored.day, restored.slot), (DayOfWeek.thu, MealSlot.middag));
      expect(saved, hasLength(2));
    });
  });
}
