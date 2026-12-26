/// Ångra after "Ta bort" on a middag also brings back the leftovers boxes
/// made from it, which the removal took out or gave another middag. The
/// service is mocked for its I/O only; the plan edits run through the real
/// `WeeklyMenuPlanService`, and the follow runs as the app runs it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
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

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

final _monday = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

final _wedLunch = BoxSlots.lunch(DayOfWeek.wed);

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

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day,
  MealSlot slot, {
  String recipeId = 'r-old',
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: recipeId,
);

Lunchbox _leftovers(
  DayOfWeek fromDay, {
  int portions = 2,
  List<String> takerIds = const ['u1'],
}) => Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: fromDay,
  portions: portions,
  takerIds: takerIds,
);

Recipe _mealPrep(String id) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {ReheatRule.tag},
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
  // The plan edits are pure; neither collaborator is called.
  final real = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );

  group('WeeklyMenuPlanService.restoreEntry with lunchboxes', () {
    final middag = _dish('e-mon', DayOfWeek.mon, MealSlot.middag);

    test('a box the removal took out comes back on its free meal', () {
      final box = _leftovers(DayOfWeek.mon);

      final back = real.restoreEntry(
        plan: _week(),
        entry: middag,
        lunchboxes: {_wedLunch: box},
      );

      expect(back.entries.single.id, middag.id);
      expect(back.lunchboxes, {_wedLunch: box});
    });

    test('a box the removal gave another middag goes back to the restored '
        'one', () {
      final box = _leftovers(DayOfWeek.mon);
      final now = _week(
        entries: [_dish('e-tue', DayOfWeek.tue, MealSlot.middag)],
        lunchboxes: {_wedLunch: _leftovers(DayOfWeek.tue)},
      );

      final back = real.restoreEntry(
        plan: now,
        entry: middag,
        lunchboxes: {_wedLunch: box},
      );

      expect(back.lunchboxes[_wedLunch]!.fromDay, DayOfWeek.mon);
    });

    test('a meal filled or a box changed since keeps what is there', () {
      final box = _leftovers(DayOfWeek.mon);
      const stock = Lunchbox(
        source: LunchboxSource.suggestion,
        recipeId: 'r-soup',
        recipeTitle: 'Soppa',
      );
      final resourcedThenEdited = _leftovers(DayOfWeek.tue, portions: 3);
      final now = _week(
        entries: [
          _dish('e-tue', DayOfWeek.tue, MealSlot.middag),
          _dish('e-thu', DayOfWeek.thu, MealSlot.lunch),
        ],
        lunchboxes: {
          _wedLunch: stock,
          BoxSlots.lunch(DayOfWeek.fri): resourcedThenEdited,
        },
      );

      final back = real.restoreEntry(
        plan: now,
        entry: middag,
        lunchboxes: {
          _wedLunch: box,
          BoxSlots.lunch(DayOfWeek.thu): box,
          BoxSlots.lunch(DayOfWeek.fri): box,
        },
      );

      expect(back.entries.map((e) => e.id), ['e-tue', 'e-thu', 'e-mon']);
      expect(back.lunchboxes, {
        _wedLunch: stock,
        BoxSlots.lunch(DayOfWeek.fri): resourcedThenEdited,
      });
    });

    test('an övrigt box comes back beside the övrigt dishes there', () {
      final box = _leftovers(DayOfWeek.mon);
      final ovrigt = (day: DayOfWeek.wed, slot: MealSlot.ovrigt);

      final back = real.restoreEntry(
        plan: _week(entries: [_dish('e-fruit', DayOfWeek.wed, ovrigt.slot)]),
        entry: middag,
        lunchboxes: {ovrigt: box},
      );

      expect(back.lunchboxes, {ovrigt: box});
    });

    test('a box not made from this middag, or on its own day, stays out', () {
      final back = real.restoreEntry(
        plan: _week(),
        entry: _dish('e-tue', DayOfWeek.tue, MealSlot.middag),
        lunchboxes: {
          _wedLunch: _leftovers(DayOfWeek.mon),
          BoxSlots.lunch(DayOfWeek.tue): _leftovers(DayOfWeek.tue),
        },
      );

      expect(back.entries.single.id, 'e-tue');
      expect(back.lunchboxes, isEmpty);
    });

    test('a refused restore brings back no box either', () {
      final now = _week(
        entries: [_dish('e-other', DayOfWeek.mon, MealSlot.middag)],
      );

      final back = real.restoreEntry(
        plan: now,
        entry: middag,
        lunchboxes: {_wedLunch: _leftovers(DayOfWeek.mon)},
      );

      expect(back, same(now));
    });

    test('with no boxes only the dish comes back and other boxes stay', () {
      final other = {BoxSlots.lunch(DayOfWeek.thu): _leftovers(DayOfWeek.tue)};

      final back = real.restoreEntry(
        plan: _week(lunchboxes: other),
        entry: middag,
      );

      expect(back.entries.single.id, middag.id);
      expect(back.lunchboxes, other);
    });
  });

  group('WeeklyMenuPlanViewModel', () {
    late _MockService service;
    late _MockRecipes recipes;
    late List<WeeklyMenuPlan> saved;
    late WeeklyMenuPlanViewModel vm;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(_FakePlan());
      registerFallbackValue(_dish('fallback', DayOfWeek.mon, MealSlot.lunch));
      registerFallbackValue(<BoxSlot, Lunchbox>{});
    });

    setUp(() {
      service = _MockService();
      recipes = _MockRecipes();
      saved = [];
      when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
      when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
      when(() => service.overflowTrayOwnerId).thenReturn(null);
      when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
      when(() => recipes.getRecipeById(any())).thenReturn(null);
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((inv) async {
        saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
      });
      when(
        () => service.removeEntry(
          plan: any(named: 'plan'),
          entryId: any(named: 'entryId'),
        ),
      ).thenAnswer(
        (inv) => real.removeEntry(
          plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
          entryId: inv.namedArguments[#entryId] as String,
        ),
      );
      when(
        () => service.restoreEntry(
          plan: any(named: 'plan'),
          entry: any(named: 'entry'),
          lunchboxes: any(named: 'lunchboxes'),
        ),
      ).thenAnswer(
        (inv) => real.restoreEntry(
          plan: inv.namedArguments[#plan] as WeeklyMenuPlan,
          entry: inv.namedArguments[#entry] as WeeklyMenuPlanEntry,
          lunchboxes: inv.namedArguments[#lunchboxes] as Map<BoxSlot, Lunchbox>,
        ),
      );
      vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: _MockShopping(),
      );
    });

    tearDown(() => vm.dispose());

    Future<void> load(WeeklyMenuPlan week) async {
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
      );
      await vm.loadWeek(_monday);
    }

    test('boxesMadeFrom names only the leftovers of that middag', () async {
      final middag = _dish('e-mon', DayOfWeek.mon, MealSlot.middag);
      final lunch = _dish('e-lunch', DayOfWeek.mon, MealSlot.lunch);
      final mine = _leftovers(DayOfWeek.mon);
      await load(
        _week(
          entries: [
            middag,
            lunch,
            _dish('e-tue', DayOfWeek.tue, MealSlot.middag),
          ],
          lunchboxes: {
            _wedLunch: mine,
            BoxSlots.lunch(DayOfWeek.thu): _leftovers(DayOfWeek.tue),
            BoxSlots.lunch(DayOfWeek.fri): const Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'r-soup',
              recipeTitle: 'Soppa',
            ),
          },
        ),
      );

      expect(vm.boxesMadeFrom(middag), {_wedLunch: mine});
      expect(vm.boxesMadeFrom(lunch), isEmpty);
      expect(
        vm.boxesMadeFrom(_dish('e-gone', DayOfWeek.mon, MealSlot.middag)),
        isEmpty,
        reason: 'not the middag the week holds on that day',
      );
    });

    test('Ta bort takes the box out and Ångra saves it back, kept by the '
        'follow', () async {
      final middag = _dish('e-mon', DayOfWeek.mon, MealSlot.middag);
      final box = _leftovers(DayOfWeek.mon);
      await load(_week(entries: [middag], lunchboxes: {_wedLunch: box}));

      final boxes = vm.boxesMadeFrom(middag);
      expect(await vm.removeEntry(middag.id), isTrue);
      expect(saved.single.lunchboxes, isEmpty, reason: 'premise');
      expect(await vm.restoreEntry(middag, lunchboxes: boxes), isTrue);

      expect(saved, hasLength(2));
      expect(saved.last.entries.single.id, middag.id);
      expect(saved.last.lunchboxes, {_wedLunch: box});
      expect(vm.plan!.lunchboxes, {_wedLunch: box});
      expect(vm.lastLunchboxChange, isNull);
    });

    test('a box the removal gave another middag goes back to the restored '
        'one in the saved week', () async {
      when(() => recipes.getRecipeById('stew')).thenReturn(_mealPrep('stew'));
      final monday = _dish(
        'e-mon',
        DayOfWeek.mon,
        MealSlot.middag,
        recipeId: 'stew',
      );
      final tuesday = _dish('e-tue', DayOfWeek.tue, MealSlot.middag);
      final box = _leftovers(DayOfWeek.tue);
      await load(
        _week(entries: [monday, tuesday], lunchboxes: {_wedLunch: box}),
      );

      final boxes = vm.boxesMadeFrom(tuesday);
      expect(await vm.removeEntry(tuesday.id), isTrue);
      expect(
        saved.single.lunchboxes[_wedLunch]!.fromDay,
        DayOfWeek.mon,
        reason: 'premise: the removal re-sourced the box',
      );
      expect(await vm.restoreEntry(tuesday, lunchboxes: boxes), isTrue);

      expect(saved.last.lunchboxes, {_wedLunch: box});
      expect(vm.lastLunchboxChange, isNull);
    });

    test('Ångra without the boxes brings back only the dish', () async {
      final middag = _dish('e-mon', DayOfWeek.mon, MealSlot.middag);
      await load(
        _week(
          entries: [middag],
          lunchboxes: {_wedLunch: _leftovers(DayOfWeek.mon)},
        ),
      );

      expect(await vm.removeEntry(middag.id), isTrue);
      expect(await vm.restoreEntry(middag), isTrue);

      expect(saved.last.entries.single.id, middag.id);
      expect(saved.last.lunchboxes, isEmpty);
    });
  });
}
