import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';

void main() {
  // Monday 2026-12-21.
  final now = DateTime(2026, 12, 21, 12);
  final monday = DateTime(2026, 12, 21);

  WeeklyMenuPlan week(
    DateTime start, {
    List<WeeklyMenuPlanEntry> entries = const [],
    Map<BoxSlot, Lunchbox> boxes = const {},
  }) => WeeklyMenuPlan(
    id: 'p-${start.day}',
    userId: 'u',
    weekStartDate: start,
    entries: entries,
    createdAt: start,
    updatedAt: start,
    lunchboxes: boxes,
  );

  WeeklyMenuPlanEntry dinner(DayOfWeek day, String id, String title) =>
      WeeklyMenuPlanEntry.create(
        day: day,
        slot: MealSlot.middag,
        recipeId: id,
        recipeTitle: title,
      );

  ThawReminderPlanner planner({
    List<String>? freezer = const ['köttfärs', 'ärtor'],
    Map<DateTime, WeeklyMenuPlan> weeks = const {},
    Map<String, List<String>> recipes = const {},
    int? reads,
  }) {
    return ThawReminderPlanner(
      freezerItems: () async => freezer,
      readWeek: (m) async => WeeklyMenuPlanRead(
        plan: weeks[m] ?? week(m),
        readFailed: false,
      ),
      ingredientNames: (entry) => recipes[entry.recipeId],
    );
  }

  test(
    'a dinner with mince, and mince in the freezer, needs a reminder',
    () async {
      final plan = await planner(
        weeks: {
          monday: week(
            monday,
            entries: [dinner(DayOfWeek.wed, 'r1', 'Köttfärssås')],
          ),
        },
        recipes: {
          'r1': ['köttfärs', 'tomat'],
        },
      ).candidates(now: now);
      expect(plan!.complete, isTrue);
      expect(plan.candidates.single.dishTitle, 'Köttfärssås');
      expect(plan.candidates.single.freezerItem, 'köttfärs');
      expect(plan.candidates.single.day, DateTime(2026, 12, 23));
    },
  );

  test('peas used frozen give nothing', () async {
    final plan = await planner(
      weeks: {
        monday: week(
          monday,
          entries: [dinner(DayOfWeek.wed, 'r2', 'Ärtsoppa')],
        ),
      },
      recipes: {
        'r2': ['ärtor', 'lök'],
      },
    ).candidates(now: now);
    expect(plan!.candidates, isEmpty);
  });

  test('looks at the next week too', () async {
    final next = DateTime(2026, 12, 28);
    final plan = await planner(
      weeks: {
        next: week(next, entries: [dinner(DayOfWeek.tue, 'r1', 'Pasta')]),
      },
      recipes: {
        'r1': ['nötfärs'],
      },
    ).candidates(now: now);
    expect(plan!.candidates.single.day, DateTime(2026, 12, 29));
  });

  test('a dinner today or earlier is left out', () async {
    final plan = await planner(
      weeks: {
        monday: week(monday, entries: [dinner(DayOfWeek.mon, 'r1', 'Pasta')]),
      },
      recipes: {
        'r1': ['köttfärs'],
      },
    ).candidates(now: now);
    expect(plan!.candidates, isEmpty);
  });

  test('a frozen meal box needs a reminder, a fridge box does not', () async {
    final plan = await planner(
      freezer: const [],
      weeks: {
        monday: week(
          monday,
          boxes: {
            (day: DayOfWeek.thu, slot: MealSlot.lunch): const Lunchbox(
              source: LunchboxSource.leftovers,
              recipeTitle: 'Gryta',
              mealBoxLocation: MealBoxLocation.freezer,
            ),
            (day: DayOfWeek.fri, slot: MealSlot.lunch): const Lunchbox(
              source: LunchboxSource.leftovers,
              recipeTitle: 'Soppa',
              mealBoxLocation: MealBoxLocation.fridge,
            ),
          },
        ),
      },
    ).candidates(now: now);
    expect(plan!.candidates.single.dishTitle, 'Gryta');
    expect(plan.candidates.single.freezerItem, isNull);
  });

  test('a recipe not in memory marks the plan incomplete', () async {
    final plan = await planner(
      weeks: {
        monday: week(monday, entries: [dinner(DayOfWeek.wed, 'gone', 'X')]),
      },
    ).candidates(now: now);
    expect(plan!.complete, isFalse);
  });

  test('an unreadable pantry or week plans nothing', () async {
    expect(await planner(freezer: null).candidates(now: now), isNull);
    final failing = ThawReminderPlanner(
      freezerItems: () async => const [],
      readWeek: (m) async =>
          WeeklyMenuPlanRead(plan: week(m), readFailed: true),
      ingredientNames: (_) => null,
    );
    expect(await failing.candidates(now: now), isNull);
  });
}
