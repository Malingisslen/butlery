// Hushållet del 5b, "Min resa": a suggestion fills only the trip's days.
// `distributeFromGeneratedMenu` with `fillDays` places nothing on another
// day: no middag, no lunch, no övrigt and no day pin.

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

Recipe _recipe(String label, {String meal = 'middag'}) => Recipe.personal(
  title: 'Recipe $label',
  description: '',
  ingredients: const [],
  instructions: const [],
  mealType: meal,
);

void main() {
  // Monday of the week; the trip is Tuesday to Thursday.
  final mon = DateTime(2026, 12, 21);
  const trip = {DayOfWeek.tue, DayOfWeek.wed, DayOfWeek.thu};
  late WeeklyMenuPlanService service;

  setUp(() {
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(null);
    service = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: userService,
    );
  });

  Set<DayOfWeek> daysOf(WeeklyMenuPlan plan, MealSlot slot) => {
    for (final e in plan.entries)
      if (e.slot == slot) e.day,
  };

  test('middag, lunch and övrigt land on the trip days only', () {
    final result = service.distributeFromGeneratedMenu(
      generated: {
        'middag': [for (var i = 0; i < 5; i++) _recipe('m$i')],
        'lunch': [for (var i = 0; i < 5; i++) _recipe('l$i', meal: 'lunch')],
        'övrigt': [for (var i = 0; i < 5; i++) _recipe('o$i', meal: 'övrigt')],
      },
      weekStart: mon,
      existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
      now: mon,
      fillDays: trip,
    );

    expect(daysOf(result.plan, MealSlot.middag), trip);
    expect(daysOf(result.plan, MealSlot.lunch), trip);
    expect(daysOf(result.plan, MealSlot.ovrigt), trip);
    // Two of each meal found no trip day left: the tray, not an allergen.
    expect(result.overflow, hasLength(6));
    expect(result.overflowReason!.allergenBlocked, isFalse);
  });

  test('a day pin outside the trip is not placed there', () {
    final taco = _recipe('taco');
    final result = service.distributeFromGeneratedMenu(
      generated: {
        'middag': [taco],
      },
      weekStart: mon,
      existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
      now: mon,
      dayPins: const [
        DayPin(
          weekdayIndex: DateTime.friday,
          mealType: 'middag',
          constraint: RecipeConstraint(count: 1),
        ),
      ],
      fillDays: trip,
    );

    expect(result.plan.entries.single.day, DayOfWeek.tue);
  });

  test('the middag days of the usual week still apply inside the trip', () {
    final result = service.distributeFromGeneratedMenu(
      generated: {
        'middag': [_recipe('a'), _recipe('b'), _recipe('c')],
      },
      weekStart: mon,
      existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
      now: mon,
      dinnerDays: const {DateTime.monday, DateTime.wednesday},
      fillDays: trip,
    );

    expect(daysOf(result.plan, MealSlot.middag), {DayOfWeek.wed});
  });

  test('without fill days every day is open, as before', () {
    final result = service.distributeFromGeneratedMenu(
      generated: {
        'övrigt': [for (var i = 0; i < 7; i++) _recipe('o$i', meal: 'övrigt')],
      },
      weekStart: mon,
      existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
      now: mon,
    );

    expect(daysOf(result.plan, MealSlot.ovrigt), DayOfWeek.values.toSet());
  });
}
