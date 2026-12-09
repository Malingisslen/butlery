/// `recipeOwnerId` on a household week's dish: stored only when non-empty,
/// carried through every rebuild of an entry, and written by the service only
/// for household weeks.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

Recipe _recipe(String id, {String? ownerId}) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: const ['x'],
    instructions: const ['y'],
    mealType: 'Middag',
    createdBy: ownerId,
  ),
  type: RecipeType.personal,
);

void main() {
  final date = DateTime(2026, 2, 3);

  WeeklyMenuPlanEntry entry({String? owner}) => WeeklyMenuPlanEntry(
    id: 'e1',
    day: DayOfWeek.mon,
    slot: MealSlot.middag,
    recipeId: 'r1',
    recipeTitle: 'Soppa',
    recipeOwnerId: owner,
  );

  group('serialization', () {
    test('a present owner is written and read back', () {
      final map = entry(owner: 'alice').toMap();
      expect(map['recipeOwnerId'], 'alice');
      expect(WeeklyMenuPlanEntry.fromMap(map).recipeOwnerId, 'alice');
    });

    test('an absent owner writes no key and reads as null', () {
      final map = entry().toMap();
      expect(map.containsKey('recipeOwnerId'), isFalse);
      expect(WeeklyMenuPlanEntry.fromMap(map).recipeOwnerId, isNull);
    });

    test('an empty string is omitted on write and null on read', () {
      expect(entry(owner: '').toMap().containsKey('recipeOwnerId'), isFalse);
      final map = entry().toMap()..['recipeOwnerId'] = '';
      expect(WeeklyMenuPlanEntry.fromMap(map).recipeOwnerId, isNull);
    });
  });

  group('survives a rebuild of the entry', () {
    test('copyWith and withChanged keep it', () {
      final moved = entry(owner: 'alice').copyWith(day: DayOfWeek.tue);
      expect(moved.recipeOwnerId, 'alice');
      expect(moved.withChanged(null).recipeOwnerId, 'alice');
    });

    test('moveEntry keeps it, also on the dish it swaps with', () {
      final service = WeeklyMenuPlanService(
        repository: _MockRepo(),
        userService: _MockUserService(),
      );
      final other = WeeklyMenuPlanEntry(
        id: 'e2',
        day: DayOfWeek.wed,
        slot: MealSlot.middag,
        recipeId: 'r2',
        recipeTitle: 'Gryta',
        recipeOwnerId: 'bob',
      );
      final plan =
          WeeklyMenuPlan.emptyHousehold(
            householdId: 'hh1',
            date: date,
          ).copyWith(
            entries: [
              entry(owner: 'alice'),
              other,
            ],
          );

      final moved = service.moveEntry(
        plan: plan,
        entryId: 'e1',
        toDay: DayOfWeek.wed,
        toSlot: MealSlot.middag,
      );

      expect(
        {for (final e in moved.entries) e.id: e.recipeOwnerId},
        {'e1': 'alice', 'e2': 'bob'},
      );
    });

    test('the merge sees a changed owner as a changed dish', () {
      expect(
        HouseholdWeekMerge.sameEntry(entry(owner: 'a'), entry(owner: 'b')),
        isFalse,
      );
      expect(
        HouseholdWeekMerge.sameEntry(entry(owner: 'a'), entry(owner: 'a')),
        isTrue,
      );
    });
  });

  group('addEntry', () {
    late WeeklyMenuPlanService service;

    setUp(() {
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'me',
          displayName: 'Test',
          email: 't@example.com',
          joinedAt: DateTime(2026, 1, 1),
          lastActiveAt: DateTime(2026, 1, 1),
        ),
      );
      service = WeeklyMenuPlanService(
        repository: _MockRepo(),
        userService: userService,
      );
    });

    WeeklyMenuPlanEntry added(WeeklyMenuPlan plan, Recipe recipe) => service
        .addEntry(
          plan: plan,
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipe: recipe,
        )
        .entries
        .single;

    final household = WeeklyMenuPlan.emptyHousehold(
      householdId: 'hh1',
      date: date,
    );

    test('a household dish carries the recipe owner', () {
      expect(
        added(household, _recipe('r1', ownerId: 'alice')).recipeOwnerId,
        'alice',
      );
    });

    test('a recipe naming no owner is the current user\'s own', () {
      expect(added(household, _recipe('r1')).recipeOwnerId, 'me');
    });

    test('a personal week never carries it', () {
      final personal = WeeklyMenuPlan.empty(userId: 'me', date: date);
      final entry = added(personal, _recipe('r1', ownerId: 'me'));
      expect(entry.recipeOwnerId, isNull);
      expect(entry.toMap().containsKey('recipeOwnerId'), isFalse);
    });

    WeeklyMenuPlanEntry swapped(WeeklyMenuPlan plan) {
      final withDish = service.addEntry(
        plan: plan,
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipe: _recipe('r1', ownerId: 'alice'),
      );
      return service
          .replaceEntryRecipe(
            plan: withDish,
            entryId: withDish.entries.single.id,
            recipeId: 'r2',
            recipeTitle: 'Ny rätt',
          )
          .entries
          .single;
    }

    test('"Byt rätt" in a household week names the current user', () {
      final entry = swapped(household);
      expect(entry.recipeId, 'r2');
      expect(entry.recipeOwnerId, 'me');
    });

    test('"Byt rätt" in a personal week leaves no owner', () {
      final entry = swapped(WeeklyMenuPlan.empty(userId: 'me', date: date));
      expect(entry.recipeId, 'r2');
      expect(entry.recipeOwnerId, isNull);
    });
  });
}
