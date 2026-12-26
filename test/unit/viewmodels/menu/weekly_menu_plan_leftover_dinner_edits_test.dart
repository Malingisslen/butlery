/// BUT-2540: edits of a week with a leftover evening, and their Ångra.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import 'leftover_dinner_vm_harness.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;
const _fri = DayOfWeek.fri;

void main() {
  final h = LeftoverVmHarness();

  setUpAll(LeftoverVmHarness.setUpAll);
  tearDownAll(LeftoverVmHarness.tearDownAll);
  tearDown(h.close);

  Future<void> open({
    List<Recipe>? library,
    MealAllergenScope? scope,
    WeekWish wish = WeekWish.none,
    int portions = 2,
    LeftoverDinner dinner = LeftoverDinner.suggested,
  }) => h.open(
    stored: weekWithEvening(portions: portions, dinner: dinner),
    library: library ?? [stew, soup, fish, spare],
    scope: scope,
    wish: wish,
  );

  group('swapping the dish the evening comes from', () {
    test('for one that does not reheat fills the evening in the same '
        'save', () async {
      await open();

      expect(await h.swap(_mon, fish), isTrue);

      expect(h.saves, hasLength(1));
      expect(h.saves.single.lunchboxes, isEmpty);
      expect(
        h.saves.single.entryAt(_mon, MealSlot.middag)!.recipeId,
        'fish',
      );
      expect(h.saves.single.entryAt(_wed, MealSlot.middag)!.recipeId, 'spare');
    });

    test('is judged the same with the switch off', () async {
      await h.open(
        stored: weekWithEvening(),
        library: [stew, soup, fish, spare],
        on: false,
      );

      await h.swap(_mon, fish);

      expect(h.eveningOn(_wed), isNull);
      expect(h.recipeOn(_wed), 'spare');
    });

    test('for one that reheats keeps the evening', () async {
      await open();

      await h.swap(_mon, bake);

      expect(h.eveningOn(_wed)!.fromDay, _mon);
      expect(h.recipeOn(_wed), isNull);
    });

    test('Ångra gives exactly the earlier week back', () async {
      await open();
      final before = h.picture();

      await h.swap(_mon, fish);
      await h.swap(_mon, stew);

      expect(h.picture(), before);
      expect(h.saves, hasLength(2));
    });

    test('Ångra brings the evening back when something else changed in '
        'between', () async {
      await open();

      await h.swap(_mon, fish);
      await h.at(
        () => h.vm.assignRecipe(day: _fri, slot: MealSlot.middag, recipe: bake),
      );
      await h.swap(_mon, stew);

      expect(h.eveningOn(_wed)!.fromDay, _mon);
      expect(h.recipeOn(_wed), isNull);
      expect(h.recipeOn(_fri), 'bake');
    });

    test('Ångra leaves a filler the user has changed', () async {
      await open(library: [stew, soup, fish, spare, bake]);

      await h.swap(_mon, fish);
      await h.swap(_wed, bake);
      await h.swap(_mon, stew);

      expect(h.recipeOn(_wed), 'bake');
      expect(h.vm.plan!.lunchboxes, isEmpty);
    });

    test('leaves the evening empty when no dish is safe then, and Ångra '
        'still brings it back', () async {
      await open(
        library: [stew, soup, fish, glutenSpare],
        scope: MealAllergenScope(household: avoidsGluten),
      );
      final before = h.picture();

      await h.swap(_mon, fish);

      expect(h.recipeOn(_wed), isNull);
      expect(h.vm.plan!.lunchboxes, isEmpty);

      await h.swap(_mon, stew);

      expect(h.picture(), before);
    });

    test('never fills with a dish holding an allergen avoided then', () async {
      await open(
        library: [glutenSpare, stew, soup, fish, spare],
        scope: MealAllergenScope(household: avoidsGluten),
      );

      await h.swap(_mon, fish);

      expect(h.recipeOn(_wed), 'spare');
    });

    test('fills with a dish the week wish keeps', () async {
      await open(
        library: [glutenSpare, stew, soup, fish, spare],
        wish: const WeekWish([
          ParsedMenuRequest(
            slotRequests: [],
            globalAllergenAvoid: {'gluten'},
            globalDietaryRequire: {},
            dayPins: [],
            trace: ExtractionTrace(),
            rawPrompt: '',
          ),
        ]),
      );

      await h.swap(_mon, fish);

      expect(h.recipeOn(_wed), 'spare');
    });
  });

  test('Ångra of a removed source dish brings dish and evening back', () async {
    await open(library: [stew, soup, spare]);
    final before = h.picture();
    final entry = h.entryOn(_mon);

    await h.at(() => h.vm.removeEntry(entry.id));
    expect(h.recipeOn(_wed), 'spare', reason: 'premise');
    await h.at(() => h.vm.restoreEntry(entry));

    expect(h.picture(), before);
  });

  test('Rensa takes the evening and Ångra puts it back', () async {
    await open();
    final before = h.picture();

    expect(await h.at(h.vm.clearWeek), isTrue);

    expect(h.vm.plan!.entries, isEmpty);
    expect(h.vm.plan!.lunchboxes, isEmpty);

    expect(await h.at(h.vm.undoClearWeek), isTrue);

    expect(h.picture(), before);
    expect(h.saves.last.lunchboxes, hasLength(1));
  });

  group('a bulk move of the source dish', () {
    Future<void> moveMonday() => h.at(() async {
      h.vm.toggleSelection(h.entryOn(_mon).id);
      await h.vm.bulkMoveSelected(
        toDay: DayOfWeek.thu,
        toSlot: MealSlot.middag,
      );
    });

    test('fills the evening in the same save, by the week wish', () async {
      await open(
        library: [stew, soup, glutenSpare, spare],
        wish: const WeekWish([
          ParsedMenuRequest(
            slotRequests: [],
            globalAllergenAvoid: {'gluten'},
            globalDietaryRequire: {},
            dayPins: [],
            trace: ExtractionTrace(),
            rawPrompt: '',
          ),
        ]),
      );

      await moveMonday();

      expect(h.saves, hasLength(1));
      expect(h.recipeOn(DayOfWeek.thu), 'stew');
      expect(h.recipeOn(_wed), 'spare');
    });

    test('that could not fill it leaves the evening to nobody else', () async {
      await open(
        library: [stew, soup, spare],
        scope: MealAllergenScope(household: avoidsGluten),
      );
      h.wishFails = true;
      await moveMonday();
      expect(h.recipeOn(_wed), isNull);
      h.wishFails = false;

      await h.at(
        () => h.vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 3),
      );

      expect(h.recipeOn(_wed), isNull);
    });
  });

  test('a wish that cannot be read fills nothing, since it may say "utan '
      'nötter"', () async {
    await open();
    h.wishFails = true;

    await h.swap(_mon, fish);

    expect(h.recipeOn(_mon), 'fish');
    expect(h.eveningOn(_wed), isNull);
    expect(h.recipeOn(_wed), isNull);
  });

  test('an edit is dropped when another week is on screen before it is '
      'made', () async {
    await open();
    final held = Completer<void>();
    h.wishHeld = held.future;

    final edit = h.at(
      () => h.vm.setEaterCount(_mon, MealSlot.middag, 4),
    );
    await h.at(() => h.vm.loadWeek(DateTime(2026, 4, 13)));
    held.complete();

    expect(await edit, isFalse);
    expect(h.saves, isEmpty);
  });

  group('a changed eater count', () {
    test('past what the recipe is enough for fills the evening', () async {
      await open(library: [stew, soup, spare]);

      await h.at(() => h.vm.setEaterCount(_wed, MealSlot.middag, 4));

      expect(h.vm.plan!.lunchboxes, isEmpty);
      expect(h.recipeOn(_wed), 'spare');
    });

    test('within it is followed by the evening\'s portions', () async {
      await open();

      await h.at(() => h.vm.setEaterCount(_wed, MealSlot.middag, 1));

      expect(h.eveningOn(_wed)!.portions, 1);
      expect(h.recipeOn(_wed), isNull);
    });
  });

  group('readers', () {
    Future<void> edit() async {
      await h.at(
        () => h.vm.assignRecipe(day: _fri, slot: MealSlot.middag, recipe: bake),
      );
      await h.at(
        () => h.vm.moveEntry(
          entryId: h.entryOn(_fri).id,
          toDay: DayOfWeek.sat,
          toSlot: MealSlot.middag,
        ),
      );
      await h.at(
        () => h.vm.setEaterCount(DayOfWeek.sat, MealSlot.middag, 3),
      );
      await h.at(() => h.vm.removeEntry(h.entryOn(DayOfWeek.sat).id));
    }

    test('a week without an evening asks them nothing', () async {
      await h.open(library: [stew, soup, bake]);

      await edit();

      expect(h.saves, hasLength(4), reason: 'premise: every edit was saved');
      expect(h.wishReads, 0);
      expect(h.dislikeReads, 0);
    });

    test('a week with one reads the wish before the edit', () async {
      await open(library: [stew, soup, bake, spare]);

      await edit();

      expect(h.wishReads, 4);
      expect(h.dislikeReads, 1);
    });
  });

  group('swapping a row of a dish (BUT-2488)', () {
    Recipe withCream(Recipe r) =>
        dish(r.id, r.title, ingredients: const ['2 dl grädde']);

    setUp(() {
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(false);
      when(
        () => flags.isEnabled(FeatureFlags.enableDishSwaps),
      ).thenReturn(true);
      TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
    });

    Future<DishSwapOutcome> swapRow(DayOfWeek day, Recipe recipe) => h.at(
      () => h.vm.swapRows(
        entryId: h.entryOn(day).id,
        recipe: recipe,
        swaps: const {0: '2 dl havregrädde'},
      ),
    );

    test('the evening comes from fills the evening, and taking the swap '
        'away brings it back', () async {
      final creamStew = withCream(stew);
      await open(library: [creamStew, soup, fish, spare]);
      final before = h.picture();

      expect(await swapRow(_mon, creamStew), DishSwapOutcome.saved);

      expect(h.vm.plan!.lunchboxes, isEmpty);
      expect(h.recipeOn(_wed), isNotNull);

      await h.at(() => h.vm.removeSwaps(h.entryOn(_mon).id));

      expect(h.picture(), before);
    });

    test('put on the evening is not undone when the leftovers could '
        'return', () async {
      final creamSpare = withCream(spare);
      await open(library: [stew, soup, creamSpare]);

      await h.swap(_mon, fish);
      expect(h.recipeOn(_wed), 'spare', reason: 'premise');
      expect(await swapRow(_wed, creamSpare), DishSwapOutcome.saved);
      await h.swap(_mon, stew);

      expect(h.recipeOn(_wed), 'spare');
      expect(h.entryOn(_wed).variants.single.chosen, '2 dl havregrädde');
      expect(h.vm.plan!.lunchboxes, isEmpty);
    });
  });
}
