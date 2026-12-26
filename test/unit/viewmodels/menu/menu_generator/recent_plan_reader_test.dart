import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator/recent_plan_reader.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPlans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

void main() {
  // A Wednesday.
  final now = DateTime(2026, 12, 23, 12);
  setUpAll(() => registerFallbackValue(DateTime(2026)));

  WeeklyMenuPlanRead week(
    DateTime date,
    Map<DayOfWeek, String> dishes, {
    bool failed = false,
  }) => WeeklyMenuPlanRead(
    plan: WeeklyMenuPlan.empty(userId: 'u', date: date).copyWith(
      entries: [
        for (final MapEntry(:key, :value) in dishes.entries)
          WeeklyMenuPlanEntry.create(
            day: key,
            slot: MealSlot.middag,
            recipeId: value,
            recipeTitle: value,
          ),
      ],
    ),
    readFailed: failed,
  );

  test('only days that have passed count as eaten; today does not', () async {
    final plans = _MockPlans();
    when(() => plans.readWeek(any())).thenAnswer((i) async {
      final date = i.positionalArguments.first as DateTime;
      return date.isAfter(DateTime(2026, 12, 20))
          ? week(date, {
              DayOfWeek.mon: 'mon',
              DayOfWeek.wed: 'today',
              DayOfWeek.fri: 'fri',
            })
          : week(date, {DayOfWeek.sun: 'lastSunday'});
    });

    final got = await withClock(
      Clock.fixed(now),
      () => readRecentPlans(plans),
    );

    expect(got.ids, {'mon', 'today', 'fri', 'lastSunday'});
    expect(got.eatenIds, {'mon', 'lastSunday'});
    expect(got.readFailed, isFalse);
  });

  test('a failed read is reported and claims nothing', () async {
    final plans = _MockPlans();
    when(() => plans.readWeek(any())).thenThrow(StateError('x'));
    final got = await readRecentPlans(plans);
    expect(got.readFailed, isTrue);
    expect(got.eatenIds, isEmpty);
  });
}
