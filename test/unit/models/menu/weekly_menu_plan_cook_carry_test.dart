/// Hushållet del 7: the cook stays on a household dish through every edit that
/// rebuilds the entry (move, swap, change stamp, swap mark). The entry is
/// rebuilt field by field, so a field left out is lost silently.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

final _stamp = ChangeStamp(by: 'me', at: DateTime.utc(2026, 12, 9, 9));

WeeklyMenuPlanEntry _cooked() => WeeklyMenuPlanEntry(
  id: 'a',
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'r-a',
  recipeTitle: 'Pannkakor',
  previousRecipeId: 'r-old',
  previousRecipeTitle: 'Gammal',
  cookId: 'kid1',
);

WeeklyMenuPlan _household() => WeeklyMenuPlan.emptyHousehold(
  householdId: 'hh1',
  date: DateTime(2026, 12, 7),
).copyWith(entries: [_cooked()]);

void main() {
  final service = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );

  group('the entry keeps its cook through', () {
    test('copyWith to another day and slot', () {
      final moved = _cooked().copyWith(
        day: DayOfWeek.wed,
        slot: MealSlot.lunch,
      );
      expect(moved.cookId, 'kid1');
    });

    test('withChanged, stamped and cleared', () {
      expect(_cooked().withChanged(_stamp).cookId, 'kid1');
      expect(_cooked().withChanged(_stamp).withChanged(null).cookId, 'kid1');
    });

    test('withoutSwapMark', () {
      final plain = _cooked().withoutSwapMark();
      expect(plain.previousRecipeId, isNull);
      expect(plain.cookId, 'kid1');
    });

    test('WeeklyMenuPlanService.moveEntry', () {
      final plan = service.moveEntry(
        plan: _household(),
        entryId: 'a',
        toDay: DayOfWeek.wed,
        toSlot: MealSlot.lunch,
      );
      final dish = plan.entries.single;
      expect(dish.day, DayOfWeek.wed);
      expect(dish.cookId, 'kid1');
    });

    test('WeeklyMenuPlanService.replaceEntryRecipe', () {
      final plan = service.replaceEntryRecipe(
        plan: _household(),
        entryId: 'a',
        recipeId: 'r-new',
        recipeTitle: 'Gryta',
      );
      final dish = plan.entries.single;
      expect(dish.recipeId, 'r-new');
      expect(dish.cookId, 'kid1');
    });
  });
}
