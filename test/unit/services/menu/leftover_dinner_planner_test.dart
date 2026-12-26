/// BUT-2540: which evenings of a suggested week become leftovers.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/menu/leftover_dinner_planner.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';

import 'leftover_dinner_fixtures.dart';

const _reheating = ['Linsgryta', 'Köttgryta', 'Lasagne', 'Linssoppa'];
const _notReheating = ['Stekt fisk', 'Pizza'];

/// One random week and everything the invariants are checked against.
class _Drawn {
  _Drawn(Random r, int eaters, {required List<int> portionChoices}) {
    for (final title in [..._reheating, ..._notReheating]) {
      var recipe = leftoverRecipe(
        title,
        title,
        portions: portionChoices[r.nextInt(portionChoices.length)],
      );
      // The automatic tag alone must not make a dish suit.
      if (title == 'Pizza') {
        recipe = recipe.copyWith(
          tagResult: TagResult(
            tags: const {'meal-prep'},
            allergenStatus: const {},
            dietaryStatus: const {},
            coverage: 1,
            generatedAt: DateTime(2026),
            generatorVersion: '1',
          ),
        );
      }
      recipes[title] = recipe;
    }
    final titles = recipes.keys.toList();
    final entries = <DayOfWeek, WeeklyMenuPlanEntry>{};
    for (final day in DayOfWeek.values) {
      if (r.nextDouble() < 0.85) {
        entries[day] = middagOf(
          day,
          titles[r.nextInt(titles.length)],
          variants: r.nextDouble() < 0.08 ? const [oneVariant] : const [],
        );
      }
    }
    final boxes = <BoxSlot, Lunchbox>{};
    // Evenings already in the week, never adjacent among themselves.
    for (final day in DayOfWeek.values) {
      if (r.nextDouble() >= 0.1) continue;
      final from = day.index - 1 - r.nextInt(2);
      if (from < 0) continue;
      final source = DayOfWeek.values[from];
      if (!entries.containsKey(source)) continue;
      if (existing.keys.any((d) => (d.index - day.index).abs() <= 1)) continue;
      if (existing.containsKey(source)) continue;
      if (existing.values.any((b) => b.fromDay == source)) continue;
      if (existing.values.any((b) => b.fromDay == day)) continue;
      entries.remove(day);
      existing[day] = eveningFrom(source, portions: eaters);
      boxes[middagAt(day)] = existing[day]!;
    }
    for (final day in DayOfWeek.values) {
      if (r.nextDouble() >= 0.2) continue;
      final from = day.index - 1 - r.nextInt(3);
      if (from < 0 || !entries.containsKey(DayOfWeek.values[from])) continue;
      final box = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.values[from],
        portions: 1 + r.nextInt(2),
      );
      boxes[BoxSlots.lunch(day)] = box;
      lunches.add(box);
    }
    week = leftoverWeek(
      entries: entries.values.toList(),
      boxes: boxes,
      counts: {
        for (final day in DayOfWeek.values)
          if (r.nextDouble() < 0.2) day: 1 + r.nextInt(eaters + 1),
      },
    );
    this.eaters = {
      for (final day in DayOfWeek.values)
        day: week.eaterCountFor(day, MealSlot.middag) ?? eaters,
    };
    cooked = entries.keys.toSet();
    open = {
      for (final day in cooked)
        if (r.nextDouble() < 0.8) day,
    };
    unsafe = {
      for (final title in titles)
        for (final day in DayOfWeek.values)
          if (r.nextDouble() < 0.1) (title, day),
    };
  }

  final recipes = <String, Recipe>{};
  final existing = <DayOfWeek, Lunchbox>{};
  final lunches = <Lunchbox>[];
  late final WeeklyMenuPlan week;
  late final Map<DayOfWeek, int> eaters;
  late final Set<DayOfWeek> cooked;
  late final Set<DayOfWeek> open;
  late final Set<(String, DayOfWeek)> unsafe;

  Map<DayOfWeek, Lunchbox> plan(int household) => LeftoverDinnerPlanner.plan(
    week: week,
    cooked: cooked,
    open: open,
    rules: leftoverRules(
      recipes,
      householdSize: household,
      safe: (recipe, day) => !unsafe.contains((recipe.id, day)),
    ),
  );

  /// Judged here from the week itself, not by asking the rules.
  void check(Map<DayOfWeek, Lunchbox> placed, String at) {
    final evenings = {...existing, ...placed};
    for (final MapEntry(key: to, value: box) in placed.entries) {
      final why = '$at, evening ${to.name}';
      final from = box.fromDay!;
      final entry = week.entryAt(from, MealSlot.middag);
      expect(entry, isNotNull, reason: '$why: source has no middag');
      expect(cooked, contains(from), reason: why);
      expect(to.index - from.index, anyOf(1, 2), reason: why);
      expect(_reheating, contains(entry!.recipeId), reason: why);
      expect(entry.variants, isEmpty, reason: why);
      final others = lunches
          .where((b) => b.fromDay == from)
          .fold(0, (sum, b) => sum + b.portions);
      expect(
        recipes[entry.recipeId]!.portions,
        greaterThanOrEqualTo(eaters[from]! + eaters[to]! + others),
        reason: '$why: not enough food',
      );
      expect(box.portions, eaters[to], reason: why);
      expect(box.dinner, LeftoverDinner.suggested, reason: why);
      expect(unsafe, isNot(contains((entry.recipeId, to))), reason: why);
      expect(evenings.keys, isNot(contains(from)), reason: why);
      expect(open, contains(to), reason: why);
      expect(
        [...lunches, ...evenings.values].any((b) => b.fromDay == to),
        isFalse,
        reason: '$why: a middag a box is made from was replaced',
      );
      expect(
        evenings.values.where((b) => b.fromDay == from),
        hasLength(1),
        reason: '$why: two evenings from one dish',
      );
      expect(
        evenings.keys.where((d) => (d.index - to.index).abs() == 1),
        isEmpty,
        reason: '$why: two evenings in a row',
      );
    }
  }
}

void main() {
  group('500 random weeks, placed without a wish', () {
    // Floors sit under the share of weeks measured with these seeds.
    const floors = {1: 0.65, 2: 0.55, 3: 0.4, 4: 0.2};

    for (final eaters in [1, 2, 3, 4]) {
      test('every evening holds up with $eaters eating', () {
        final random = Random(2540 + eaters);
        var withEvening = 0;
        for (var i = 0; i < 500; i++) {
          final drawn = _Drawn(random, eaters, portionChoices: [2, 4, 6, 8]);
          final placed = drawn.plan(eaters);
          drawn.check(placed, 'week $i');
          if (placed.isNotEmpty) withEvening++;
        }
        expect(withEvening / 500, greaterThan(floors[eaters]!));
      });
    }
  });

  group('direct cases', () {
    final recipes = {
      'stew': leftoverRecipe('stew', 'Linsgryta'),
      'soup': leftoverRecipe('soup', 'Linssoppa'),
      'bake': leftoverRecipe('bake', 'Lasagne'),
      'stew2': leftoverRecipe('stew2', 'Köttgryta'),
      'fish': leftoverRecipe('fish', 'Stekt fisk'),
      'none': leftoverRecipe('none', 'Linsgryta', portions: null),
    };

    Map<DayOfWeek, Lunchbox> plan(
      WeeklyMenuPlan week, {
      required Set<DayOfWeek> open,
      LeftoverWish wish = LeftoverWish.none,
      int? household = 2,
    }) => LeftoverDinnerPlanner.plan(
      week: week,
      cooked: {for (final e in week.entries) e.day},
      open: open,
      rules: leftoverRules(recipes, householdSize: household),
      wish: wish,
    );

    Map<DayOfWeek, DayOfWeek?> sources(Map<DayOfWeek, Lunchbox> boxes) => {
      for (final e in boxes.entries) e.key: e.value.fromDay,
    };

    final monday = leftoverWeek(
      middagar: {
        DayOfWeek.mon: 'stew',
        DayOfWeek.tue: 'fish',
        DayOfWeek.wed: 'fish',
        DayOfWeek.thu: 'fish',
      },
    );

    test('two days after the cooking goes before one', () {
      final boxes = plan(monday, open: {DayOfWeek.tue, DayOfWeek.wed});

      expect(sources(boxes), {DayOfWeek.wed: DayOfWeek.mon});
      expect(boxes[DayOfWeek.wed]!.portions, 2);
      expect(boxes[DayOfWeek.wed]!.dinner, LeftoverDinner.suggested);
    });

    test('the day after is taken when the second day is not open', () {
      expect(sources(plan(monday, open: {DayOfWeek.tue})), {
        DayOfWeek.tue: DayOfWeek.mon,
      });
    });

    test('the third day is used only when the wish asks for it', () {
      expect(plan(monday, open: {DayOfWeek.thu}), isEmpty);

      final asked = plan(
        monday,
        open: {DayOfWeek.thu},
        wish: const LeftoverWish(days: {4}),
      );

      expect(sources(asked), {DayOfWeek.thu: DayOfWeek.mon});
      expect(asked[DayOfWeek.thu]!.dinner, LeftoverDinner.asked);
    });

    WeeklyMenuPlan fiveDays() => leftoverWeek(
      middagar: {
        DayOfWeek.mon: 'stew',
        DayOfWeek.tue: 'soup',
        DayOfWeek.wed: 'bake',
        DayOfWeek.thu: 'stew2',
        DayOfWeek.fri: 'fish',
      },
    );
    const allFive = {
      DayOfWeek.mon,
      DayOfWeek.tue,
      DayOfWeek.wed,
      DayOfWeek.thu,
      DayOfWeek.fri,
    };

    test('a wished day gets the evening and no other day does', () {
      final boxes = plan(
        fiveDays(),
        open: allFive,
        wish: const LeftoverWish(days: {4}),
      );

      expect(sources(boxes), {DayOfWeek.thu: DayOfWeek.tue});
    });

    test('a wished number gives that many evenings', () {
      final one = plan(
        fiveDays(),
        open: allFive,
        wish: const LeftoverWish(count: 1),
      );

      expect(sources(one), {DayOfWeek.wed: DayOfWeek.mon});
      expect(
        sources(plan(fiveDays(), open: allFive)),
        {DayOfWeek.wed: DayOfWeek.mon, DayOfWeek.fri: DayOfWeek.thu},
        reason: 'premise: without the number there are two',
      );
    });

    test('cooking three times of five middagar leaves two evenings', () {
      final boxes = plan(
        fiveDays(),
        open: allFive,
        wish: const LeftoverWish(cookTimes: 3),
      );

      expect(boxes, hasLength(2));
      expect(
        plan(fiveDays(), open: allFive, wish: const LeftoverWish(cookTimes: 5)),
        isEmpty,
      );
    });

    test('a wish for no leftovers gives none', () {
      expect(
        plan(fiveDays(), open: allFive, wish: const LeftoverWish(off: true)),
        isEmpty,
      );
    });

    WeeklyMenuPlan two(WeeklyMenuPlanEntry first) => leftoverWeek(
      entries: [first, middagOf(DayOfWeek.wed, 'fish')],
    );

    test('a dish cooked with a chosen alternative gives none', () {
      expect(
        plan(two(middagOf(DayOfWeek.mon, 'stew')), open: {DayOfWeek.wed}),
        hasLength(1),
      );
      expect(
        plan(
          two(middagOf(DayOfWeek.mon, 'stew', variants: const [oneVariant])),
          open: {DayOfWeek.wed},
        ),
        isEmpty,
      );
    });

    test('a recipe without portions gives none', () {
      expect(
        plan(two(middagOf(DayOfWeek.mon, 'none')), open: {DayOfWeek.wed}),
        isEmpty,
      );
    });

    test('nobody having said how many eat gives none', () {
      expect(
        plan(monday, open: {DayOfWeek.wed}, household: null),
        isEmpty,
      );
      expect(plan(monday, open: {DayOfWeek.wed}), hasLength(1));
    });

    test('nobody home that evening gives none, whatever the household '
        'size', () {
      WeeklyMenuPlan withHome(List<String> who) => leftoverWeek(
        entries: monday.entries,
        presence: {DayOfWeek.wed: who},
      );

      expect(plan(withHome(['a', 'b']), open: {DayOfWeek.wed}), hasLength(1));
      expect(plan(withHome([]), open: {DayOfWeek.wed}), isEmpty);
    });

    group('four eating from four portions', () {
      final week = leftoverWeek(
        middagar: {DayOfWeek.mon: 'stew', DayOfWeek.wed: 'fish'},
      );

      test('nothing is placed unasked', () {
        expect(plan(week, open: {DayOfWeek.wed}, household: 4), isEmpty);
      });

      test('an asked evening is a bigger batch', () {
        for (final wish in const [
          LeftoverWish(count: 1),
          LeftoverWish(days: {3}),
        ]) {
          final box = plan(
            week,
            open: {DayOfWeek.wed},
            household: 4,
            wish: wish,
          )[DayOfWeek.wed]!;

          expect(box.dinner, LeftoverDinner.asked);
          expect(box.portions, 4);
          expect(box.fromDay, DayOfWeek.mon);
        }
      });
    });
  });

  group('LeftoverEaters.at', () {
    int? at(WeeklyMenuPlan week, {int? household = 5}) =>
        LeftoverEaters.at(week, DayOfWeek.mon, householdSize: household);

    test('the count goes before the ticked members, and those before the '
        'household', () {
      expect(
        at(
          leftoverWeek(
            counts: {DayOfWeek.mon: 3},
            presence: {
              DayOfWeek.mon: ['a'],
            },
          ),
        ),
        3,
      );
      expect(
        at(
          leftoverWeek(
            presence: {
              DayOfWeek.mon: ['a', 'b'],
            },
          ),
        ),
        2,
      );
      expect(at(leftoverWeek()), 5);
      expect(at(leftoverWeek(), household: 0), isNull);
    });
  });
}
