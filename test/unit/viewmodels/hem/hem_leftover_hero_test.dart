/// BUT-2540: an evening of leftovers on Hem. It is that day's dinner, it
/// always has a verdict, and "Byt rätt" and its Ångra write the week.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_dinner.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

import '../menu/leftover_dinner_vm_harness.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

/// The real plan edits over one week held in memory.
class _OneWeek extends WeeklyMenuPlanService {
  _OneWeek(this.stored)
    : super(repository: _MockRepo(), userService: _MockUserService());

  WeeklyMenuPlan stored;
  int saves = 0;
  int reads = 0;

  @override
  Future<WeeklyMenuPlanRead> readWeek(DateTime date) async {
    reads++;
    return WeeklyMenuPlanRead(plan: stored, readFailed: false);
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    saves++;
    stored = plan;
  }
}

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;

final _monday = DateTime(2026, 4, 6, 17);
final _tuesday = DateTime(2026, 4, 7, 17);
final _wednesday = DateTime(2026, 4, 8, 17);

void main() {
  late _OneWeek weeks;
  late List<WeeklyMenuPlan> scopesRead;
  late Map<String, Recipe> recipes;

  setUp(() {
    weeks = _OneWeek(weekWithEvening());
    scopesRead = [];
    recipes = {
      for (final r in [stew, soup, spare]) r.id: r,
    };
  });

  HemViewModel build({
    MealAllergenScope? scope,
    Future<MealAllergenScope> Function()? scopeNow,
    Future<WeekWish> Function()? wish,
    bool scopeFails = false,
    UserAllergenPreferences prefs = avoidsNothing,
  }) {
    final vm = HemViewModel(
      readWeek: weeks.readWeek,
      recipeById: (id) => recipes[id],
      pantry: () async => const [],
      isOnline: () => true,
      library: () => recipes.values.toList(),
      householdPrefs: () async => prefs,
      replaceDish: (_) async => HemDishWrite.changed,
      weekWish: wish == null ? null : (_) => wish(),
      leftoverDinner: HemLeftoverDinner(
        recipeById: (id) => recipes[id],
        householdSize: (_) => 2,
        allergenScope: (plan) async {
          scopesRead.add(plan);
          if (scopeFails) throw StateError('household unreadable');
          if (scopeNow != null) return scopeNow();
          return scope ?? MealAllergenScope(household: avoidsNothing);
        },
        replace: (shown, evening, to) => hemReplaceEvening(
          weeks,
          shown,
          evening,
          to,
          recipeById: (id) => recipes[id],
          profile: () => null,
        ),
        undo: (swap) => hemUndoEvening(weeks, swap),
      ),
    );
    addTearDown(vm.dispose);
    return vm;
  }

  Future<HemHero> heroOn(DateTime now, HemViewModel vm) async {
    await withClock(Clock.fixed(now), vm.load);
    return vm.hero!;
  }

  group('hemHeroEntry', () {
    test('an evening of leftovers is the dinner of its day', () {
      final tonight = hemHeroEntry(weekWithEvening(), _wednesday)!;

      expect(tonight.entry.recipeId, 'stew');
      expect(tonight.entry.day, _wed);
      expect(tonight.isTonight, isTrue);
      expect(tonight.isLeftovers, isTrue);
    });

    test('a dish on the day before it comes first', () {
      final tonight = hemHeroEntry(weekWithEvening(), _tuesday)!;

      expect(tonight.entry.id, 'e-tue');
      expect(tonight.isLeftovers, isFalse);
    });

    test('a leftovers lunchbox is no dinner', () {
      expect(
        hemHeroEntry(weekWithEvening(dinner: null), _wednesday),
        isNull,
      );
    });
  });

  group('the card', () {
    test('says which day the food was cooked and that it is safe', () async {
      final hero = await heroOn(
        _wednesday,
        build(scope: MealAllergenScope(household: avoidsGluten)),
      );

      expect(hero.isSuggestion, isFalse);
      expect(hero.isTonight, isTrue);
      expect(hero.entry, isNull, reason: 'no dish of the week to edit');
      expect(hero.leftover!.title, 'Linsgryta');
      expect(hero.leftoverFrom, _mon);
      expect(hero.leftoverVerdict, LunchboxVerdict.safe);
    });

    test('says when those eating tonight avoid it', () async {
      recipes['stew'] = dish('stew', 'Linsgryta', gluten: TriState.contains);
      final hero = await heroOn(
        _wednesday,
        build(
          scope: MealAllergenScope(
            household: avoidsNothing,
            byMeal: {(_wed, MealSlot.middag): avoidsGluten},
          ),
        ),
      );

      expect(hero.leftoverVerdict, LunchboxVerdict.unsafe);
    });

    test('is unjudged when the allergens cannot be read', () async {
      final hero = await heroOn(_wednesday, build(scopeFails: true));

      expect(hero.leftover!.title, 'Linsgryta');
      expect(hero.leftoverVerdict, LunchboxVerdict.unjudged);
    });

    test('is unjudged without its recipe, and judged when the library '
        'lands', () async {
      recipes.remove('stew');
      final vm = build();
      expect(
        (await heroOn(_wednesday, vm)).leftoverVerdict,
        LunchboxVerdict.unjudged,
      );

      recipes['stew'] = stew;
      await withClock(Clock.fixed(_wednesday), vm.resolveRecipe);

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.safe);
      expect(scopesRead, hasLength(1));
    });

    test('a recipe edited after the week was read is judged again', () async {
      final vm = build(scope: MealAllergenScope(household: avoidsGluten));
      expect(
        (await heroOn(_wednesday, vm)).leftoverVerdict,
        LunchboxVerdict.safe,
      );
      var told = 0;
      vm.addListener(() => told++);

      recipes['stew'] = dish('stew', 'Linsgryta', gluten: TriState.contains);
      await withClock(Clock.fixed(_wednesday), vm.resolveRecipe);

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
      expect(told, greaterThan(0));

      recipes.remove('stew');
      await withClock(Clock.fixed(_wednesday), vm.resolveRecipe);

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unjudged);
      expect(scopesRead, hasLength(1));
    });

    test('a recipe edited while the week is being read is judged as it is '
        'now', () async {
      final reading = Completer<MealAllergenScope>();
      final wish = Completer<WeekWish>();
      final vm = build(scopeNow: () => reading.future, wish: () => wish.future);
      final loading = withClock(Clock.fixed(_wednesday), vm.load);
      reading.complete(MealAllergenScope(household: avoidsGluten));
      await pumpEventQueue();

      recipes['stew'] = dish('stew', 'Linsgryta', gluten: TriState.contains);
      wish.complete(WeekWish.none);
      await loading;

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
    });

    test('allergies changed since are read when Hem is back', () async {
      var scope = MealAllergenScope(household: avoidsNothing);
      recipes['stew'] = dish('stew', 'Linsgryta', gluten: TriState.contains);
      final vm = build(scopeNow: () async => scope);
      expect(
        (await heroOn(_wednesday, vm)).leftoverVerdict,
        LunchboxVerdict.safe,
      );

      scope = MealAllergenScope(household: avoidsGluten);
      await withClock(Clock.fixed(_wednesday), vm.rereadAllergens);

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
    });

    test('a slow earlier read does not put the older allergies back', () async {
      recipes['stew'] = dish('stew', 'Linsgryta', gluten: TriState.contains);
      final slow = Completer<MealAllergenScope>();
      final answers = [
        slow.future,
        Future.value(MealAllergenScope(household: avoidsGluten)),
      ];
      final vm = build(scopeNow: () => answers.removeAt(0));
      final first = withClock(Clock.fixed(_wednesday), vm.load);
      await pumpEventQueue();
      await heroOn(_wednesday, vm);
      slow.complete(MealAllergenScope(household: avoidsNothing));
      await first;

      await withClock(Clock.fixed(_wednesday), vm.resolveRecipe);

      expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
    });

    test('coming back to any other dinner reads nothing', () async {
      final vm = build();
      await heroOn(_tuesday, vm);
      final reads = weeks.reads;

      await withClock(Clock.fixed(_tuesday), vm.rereadAllergens);

      expect(weeks.reads, reads);
      expect(scopesRead, isEmpty);
    });

    test('any other day reads no allergens for it', () async {
      final hero = await heroOn(_tuesday, build());

      expect(hero.entry!.id, 'e-tue');
      expect(hero.leftoverVerdict, isNull);
      expect(scopesRead, isEmpty);
    });
  });

  test('"Börja laga" on the first evening cooks for both', () async {
    weeks.stored = weeks.stored.copyWith(
      eaterCounts: const {
        _mon: {MealSlot.middag: 3},
      },
    );
    final vm = build();
    await heroOn(_monday, vm);
    expect(vm.cookedPortionsOf(stew), 5);

    await heroOn(_tuesday, vm);
    expect(vm.cookedPortionsOf(soup), isNull);
  });

  group('"Byt rätt" on the evening', () {
    test('cooks another dish then, and Ångra brings the leftovers '
        'back', () async {
      final before = weeks.stored;
      final vm = build();
      await heroOn(_wednesday, vm);
      expect(vm.canSwapDish, isTrue);

      final done = await withClock(
        Clock.fixed(_wednesday),
        vm.swapPlannedDish,
      );

      expect(done.status, HemSwapStatus.swapped);
      expect(weeks.saves, 1);
      expect(weeks.stored.entryAt(_wed, MealSlot.middag)!.recipeId, 'spare');
      expect(weeks.stored.lunchboxes, isEmpty);

      final undone = await withClock(
        Clock.fixed(_wednesday),
        () => vm.undoDishSwap(done.swap!),
      );

      expect(undone, HemSwapStatus.swapped);
      expect(weeks.stored.entryAt(_wed, MealSlot.middag), isNull);
      expect(weeks.stored.lunchboxes, before.lunchboxes);
    });

    test('never offers a dish the household avoids', () async {
      recipes['spare'] = glutenSpare;
      recipes['soup'] = dish('soup', 'Linssoppa', gluten: TriState.contains);
      final vm = build(prefs: avoidsGluten);
      await heroOn(_wednesday, vm);

      expect(vm.canSwapDish, isFalse);
    });

    test('writes nothing when the week changed on another phone', () async {
      final vm = build();
      await heroOn(_wednesday, vm);
      weeks.stored = weeks.stored.copyWith(lunchboxes: const {});

      final done = await withClock(
        Clock.fixed(_wednesday),
        vm.swapPlannedDish,
      );

      expect(done.status, HemSwapStatus.unchanged);
      expect(weeks.saves, 0);
    });

    test('Ångra writes nothing when the first dish is another now', () async {
      final vm = build();
      await heroOn(_wednesday, vm);
      final done = await withClock(
        Clock.fixed(_wednesday),
        vm.swapPlannedDish,
      );
      final monday = weeks.stored.entryAt(_mon, MealSlot.middag)!;
      weeks.stored = weeks.replaceEntryRecipe(
        plan: weeks.stored,
        entryId: monday.id,
        recipeId: 'other',
        recipeTitle: 'other',
      );

      final undone = await withClock(
        Clock.fixed(_wednesday),
        () => vm.undoDishSwap(done.swap!),
      );

      expect(undone, HemSwapStatus.unchanged);
      expect(weeks.saves, 1);
      expect(weeks.stored.lunchboxes, isEmpty);
    });
  });
}
