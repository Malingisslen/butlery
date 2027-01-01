/// BUT-2761: Hem says what the week says of a planned dish the household
/// cannot eat, and never stays silent about one it could not judge.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

import '../menu/leftover_dinner_vm_harness.dart';

final _now = DateTime(2026, 4, 6, 17);

WeeklyMenuPlan _week({bool planned = true}) =>
    WeeklyMenuPlan.empty(userId: 'u1', date: _now).copyWith(
      entries: [
        if (planned)
          const WeeklyMenuPlanEntry(
            id: 'e-mon',
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'tonight',
            recipeTitle: 'Lasagne',
          ),
      ],
    );

void main() {
  late Map<String, Recipe> recipes;
  late UserAllergenPreferences household;
  late WeeklyMenuPlan week;
  late bool readFails;
  late int reads;

  setUp(() {
    recipes = {'tonight': dish('tonight', 'Lasagne')};
    household = avoidsGluten;
    week = _week();
    readFails = false;
    reads = 0;
  });

  Future<HemViewModel> load() async {
    final vm = HemViewModel(
      readWeek: (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
      recipeById: (id) => recipes[id],
      pantry: () async => const [],
      isOnline: () => true,
      library: () => recipes.values.toList(),
      householdPrefs: () async => household,
      allergenScopeOn: () => false,
      allergenScope: (_) async {
        reads++;
        if (readFails) throw StateError('household unreadable');
        return MealAllergenScope(household: household);
      },
    );
    addTearDown(vm.dispose);
    await withClock(Clock.fixed(_now), vm.load);
    await pumpEventQueue();
    return vm;
  }

  void tonight(TriState gluten) =>
      recipes['tonight'] = dish('tonight', 'Lasagne', gluten: gluten);

  for (final (gluten, verdict) in [
    (TriState.free, null),
    (TriState.contains, LunchboxVerdict.unsafe),
    (TriState.unknown, LunchboxVerdict.unjudged),
  ]) {
    test('tonight\'s dish whose gluten is ${gluten.name}', () async {
      tonight(gluten);
      expect((await load()).dishVerdict, verdict);
    });
  }

  test('a dish whose recipe is not on the phone is unjudged', () async {
    recipes.clear();
    expect((await load()).dishVerdict, LunchboxVerdict.unjudged);
  });

  test('allergies that cannot be read leave the dish unjudged', () async {
    readFails = true;
    expect((await load()).dishVerdict, LunchboxVerdict.unjudged);
  });

  test('a household that avoids nothing gets no line', () async {
    household = avoidsNothing;
    tonight(TriState.contains);
    expect((await load()).dishVerdict, isNull);
  });

  test('an allergy added elsewhere shows when Hem is seen again', () async {
    household = avoidsNothing;
    tonight(TriState.contains);
    final vm = await load();
    var told = 0;
    vm.addListener(() => told++);

    household = avoidsGluten;
    await vm.rereadAllergens();
    await pumpEventQueue();

    expect(vm.dishVerdict, LunchboxVerdict.unsafe);
    expect(told, greaterThan(0));
  });

  test(
    'the week read again is judged without reading the household again',
    () async {
      final vm = await load();
      expect(reads, 1);
      tonight(TriState.contains);

      await withClock(Clock.fixed(_now), vm.cooksChanged);

      expect(vm.dishVerdict, LunchboxVerdict.unsafe);
      expect(reads, 1);
    },
  );

  test(
    'a recipe that changes after the week was read is judged again',
    () async {
      final vm = await load();
      expect(vm.dishVerdict, isNull);
      var told = 0;
      vm.addListener(() => told++);

      tonight(TriState.contains);
      await withClock(Clock.fixed(_now), vm.resolveRecipe);

      expect(vm.dishVerdict, LunchboxVerdict.unsafe);
      expect(told, greaterThan(0));
    },
  );

  test('a suggestion reads no household for a line it never shows', () async {
    week = _week(planned: false);
    final vm = await load();

    expect(vm.dishVerdict, isNull);
    await vm.rereadAllergens();
    await pumpEventQueue();
    expect(reads, 0);
  });
}
