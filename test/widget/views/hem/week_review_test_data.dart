import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';

WeeklyMenuPlanEntry _entry(String id, DayOfWeek day, String title) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-$id',
      recipeTitle: title,
    );

// Monday 6 July 2026.
WeekReviewCard weekReviewTestCard({bool refusedBefore = false}) {
  final week = WeeklyMenuPlan(
    id: 'w',
    userId: 'u',
    weekStartDate: DateTime(2026, 7, 6),
    entries: const [],
    createdAt: DateTime(2026, 7, 1),
    updatedAt: DateTime(2026, 7, 1),
  );
  return WeekReviewCard(
    week: week,
    refusedBefore: refusedBefore,
    dinners: [
      WeekReviewDinner(
        entry: _entry('a', DayOfWeek.mon, 'Köttbullar'),
        date: DateTime(2026, 7, 6),
        cookedOn: null,
      ),
      WeekReviewDinner(
        entry: _entry('b', DayOfWeek.tue, 'Fiskgratäng'),
        date: DateTime(2026, 7, 7),
        cookedOn: DateTime(2026, 7, 7),
      ),
      WeekReviewDinner(
        entry: _entry('c', DayOfWeek.wed, 'Pasta'),
        date: DateTime(2026, 7, 8),
        cookedOn: null,
      ),
    ],
  );
}
