/// BUT-2540: "Kopiera veckan" from the calendar judges an evening of
/// leftovers for the week copied into, not the one on screen.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import 'leftover_dinner_vm_harness.dart';

const _wed = DayOfWeek.wed;

void main() {
  final h = LeftoverVmHarness();
  final next = leftoverMon.add(const Duration(days: 7));

  setUpAll(LeftoverVmHarness.setUpAll);
  tearDownAll(LeftoverVmHarness.tearDownAll);
  tearDown(h.close);

  Future<WeeklyMenuPlan> copied() async {
    expect(await h.at(() => h.vm.copyWeekToNext()), 2);
    return h.saves.lastWhere((w) => w.weekStartDate == next);
  }

  /// [now] on the week on screen, [then] on the week copied into.
  Future<MealAllergenScope> Function(WeeklyMenuPlan) scopes(
    MealAllergenScope now,
    MealAllergenScope then,
  ) =>
      (week) async => week.weekStartDate == next ? then : now;

  final glutenStew = [
    dish('stew', 'Linsgryta', gluten: TriState.contains),
    soup,
  ];
  final all = MealAllergenScope(household: avoidsNothing);
  final gluten = MealAllergenScope(household: avoidsGluten);

  test('the evening follows when the dish suits those eating then', () async {
    await h.open(
      stored: weekWithEvening(),
      library: glutenStew,
      scopeFor: scopes(gluten, all),
    );

    expect((await copied()).leftoverEvenings.keys, [_wed]);
  });

  test('a dish someone eating then avoids leaves it open', () async {
    await h.open(
      stored: weekWithEvening(),
      library: glutenStew,
      scopeFor: scopes(all, gluten),
    );

    expect((await copied()).lunchboxes, isEmpty);
  });

  test('allergens nobody could read leave it open', () async {
    await h.open(
      stored: weekWithEvening(),
      scopeFor: scopes(
        all,
        MealAllergenScope(household: avoidsNothing, isComplete: false),
      ),
    );

    expect((await copied()).lunchboxes, isEmpty);
  });

  test('turned off, by the flag or in the usual week, leaves it open and '
      'reads no allergens for the next week', () async {
    for (final (on, wanted) in [(false, true), (true, false)]) {
      final asked = <DateTime>[];
      await h.open(
        stored: weekWithEvening(),
        on: on,
        wanted: wanted,
        scopeFor: (week) async {
          asked.add(week.weekStartDate);
          return all;
        },
      );

      expect((await copied()).lunchboxes, isEmpty);
      expect(asked, isNot(contains(next)));
      if (!on) await h.close();
    }
  });
}
