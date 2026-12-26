/// "Ta med nästa vecka" (BUT-2541): one service for a planner with a household
/// (a wish with their own heart) and one without (a date on their own recipe).
/// Ångra takes back only what the mark itself made.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockWishes extends Mock implements HouseholdDishWishService {}

class _MockRecipes extends Mock implements UnifiedRecipeService {}

const _me = 'alice';
const _hid = 'hh1';
final _now = DateTime(2026, 12, 26, 12);

Recipe _recipe(String id, {String owner = _me, DateTime? marked}) {
  final recipe = RecipeFactory.build(
    id: id,
    title: 'Rätt $id',
    mealType: 'Middag',
    createdBy: owner,
  );
  return marked == null ? recipe : recipe.copyWith(nextWeekAt: marked);
}

void main() {
  late _MockWishes wishes;
  late _MockRecipes recipes;
  late Map<String, Recipe> own;
  late List<(String, DateTime?)> written;
  late NextWeekService service;
  String? household;
  Object? scopeError;
  var adult = true;
  var shared = <Recipe>[];
  var sharedReads = 0;

  setUpAll(
    () => registerFallbackValue((ownerId: '', recipeId: '', title: '')),
  );

  setUp(() {
    wishes = _MockWishes();
    recipes = _MockRecipes();
    own = {};
    written = [];
    household = null;
    scopeError = null;
    adult = true;
    shared = [];
    sharedReads = 0;
    when(() => recipes.recipes).thenAnswer((_) => own.values.toList());
    when(
      () => recipes.getRecipeById(any()),
    ).thenAnswer((i) => own[i.positionalArguments.single]);
    when(() => recipes.setNextWeekAt(any(), any())).thenAnswer((i) async {
      final id = i.positionalArguments[0] as String;
      final at = i.positionalArguments[1] as DateTime?;
      written.add((id, at));
      own[id] = own[id]!.copyWith(nextWeekAt: at);
      return true;
    });
    service = NextWeekService(
      currentUserId: () => _me,
      isAdult: () => adult,
      householdIdFor: (_) async {
        if (scopeError case final e?) throw e;
        return household;
      },
      wishes: () => wishes,
      recipes: () => recipes,
      sharedRecipesFor: (_) async {
        sharedReads++;
        return shared;
      },
    );
  });

  void heart(DishWishHeartOutcome outcome) => when(
    () => wishes.create(any(), any()),
  ).thenAnswer((_) async => outcome);

  Future<T> at<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_now), body);

  Recipe hold(Recipe recipe) => own[recipe.id] = recipe;

  group('without a household', () {
    test('marks the own recipe in one write, and Ångra takes it off', () async {
      final soup = hold(_recipe('soup'));
      final mark = await at(() => service.mark(soup));
      expect(mark.outcome, NextWeekMarkOutcome.marked);
      expect(written, [('soup', _now)]);
      expect(await at(() => service.isMarked(soup)), isTrue);
      expect(at(() async => service.ownMarked().single.id), completion('soup'));

      expect(await at(() => service.undo(mark)), NextWeekUndo.undone);
      expect(written.last, ('soup', null));
      expect(await at(() => service.isMarked(soup)), isFalse);
      verifyZeroInteractions(wishes);
    });

    test(
      'a recipe already marked keeps its date, and Ångra leaves it',
      () async {
        final soup = hold(
          _recipe('soup', marked: _now.subtract(const Duration(days: 3))),
        );
        final mark = await at(() => service.mark(soup));
        expect(mark.outcome, NextWeekMarkOutcome.alreadyMarked);
        expect(await at(() => service.undo(mark)), NextWeekUndo.undone);
        expect(written, isEmpty);
      },
    );

    test('a mark older than 28 days is no mark, and is renewed', () async {
      final soup = hold(
        _recipe('soup', marked: _now.subtract(const Duration(days: 29))),
      );
      expect(await at(() => service.isMarked(soup)), isFalse);
      expect(await at(() async => service.ownMarked()), isEmpty);
      final mark = await at(() => service.mark(soup));
      expect(mark.outcome, NextWeekMarkOutcome.marked);
      expect(written, [('soup', _now)]);
    });

    test('only the own recipe is offered, without a read', () async {
      expect(await service.canMark(hold(_recipe('mine'))), isTrue);
      expect(sharedReads, 0);
      final theirs = _recipe('theirs', owner: 'bob');
      expect(await service.canMark(theirs), isFalse);
      expect(sharedReads, 0);
      expect(
        (await service.mark(theirs)).outcome,
        NextWeekMarkOutcome.notOffered,
      );
      expect(written, isEmpty);
    });

    test('a refused write says so', () async {
      when(
        () => recipes.setNextWeekAt(any(), any()),
      ).thenAnswer((_) async => false);
      final mark = await at(() => service.mark(hold(_recipe('soup'))));
      expect(mark.outcome, NextWeekMarkOutcome.failed);
      expect(mark.stands, isFalse);
    });

    test(
      'the page lists the oldest first and offers the rest by title',
      () async {
        hold(_recipe('b', marked: _now.subtract(const Duration(days: 1))));
        hold(_recipe('a', marked: _now.subtract(const Duration(days: 4))));
        hold(_recipe('d'));
        hold(_recipe('c'));
        hold(_recipe('planned'));
        hold(_recipe('theirs', owner: 'bob'));
        await at(() async {
          expect(service.ownMarked().map((r) => r.id), ['a', 'b']);
          expect(
            service.ownOffered(plannedRecipeIds: {'planned'}).map((r) => r.id),
            ['c', 'd'],
          );
        });
      },
    );
  });

  group('with a household', () {
    setUp(() => household = _hid);

    test('is a wish with my heart, and Ångra takes only my heart', () async {
      heart(DishWishHeartOutcome.hearted);
      when(
        () => wishes.removeMyHeart(any(), any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.unhearted);
      final mark = await service.mark(hold(_recipe('soup')));
      expect(mark.outcome, NextWeekMarkOutcome.marked);
      const wish = (ownerId: _me, recipeId: 'soup', title: 'Rätt soup');
      verify(() => wishes.create(_hid, wish)).called(1);
      expect(written, isEmpty);

      expect(await service.undo(mark), NextWeekUndo.undone);
      verify(() => wishes.removeMyHeart(_hid, wish)).called(1);
      verifyNever(() => wishes.toggleMyHeart(any(), any()));
    });

    test('a heart that was there before is left by Ångra', () async {
      heart(DishWishHeartOutcome.unchanged);
      final mark = await service.mark(hold(_recipe('soup')));
      expect(mark.outcome, NextWeekMarkOutcome.alreadyMarked);
      expect(mark.stands, isTrue);
      expect(await service.undo(mark), NextWeekUndo.undone);
      verifyNever(() => wishes.removeMyHeart(any(), any()));
    });

    test('offline, a full household and an unknown household are told '
        'apart', () async {
      final soup = hold(_recipe('soup'));
      when(
        () => wishes.create(any(), any()),
      ).thenThrow(const DishWishOfflineException());
      expect((await service.mark(soup)).outcome, NextWeekMarkOutcome.offline);
      when(
        () => wishes.create(any(), any()),
      ).thenThrow(const DishWishCapReachedException());
      expect((await service.mark(soup)).outcome, NextWeekMarkOutcome.full);
      scopeError = const HouseholdWeekScopeUnknownException();
      expect((await service.mark(soup)).outcome, NextWeekMarkOutcome.offline);
    });

    test('an adult is also offered what the household shares, a teen '
        'not', () async {
      final theirs = _recipe('theirs', owner: 'bob');
      expect(await service.canMark(theirs), isFalse);
      shared = [theirs];
      expect(await service.canMark(theirs), isTrue);
      adult = false;
      expect(await service.canMark(theirs), isFalse);
      expect(await service.canMark(hold(_recipe('mine'))), isTrue);
    });

    test('isMarked is my heart, not somebody else\'s', () async {
      HouseholdDishWish wish(List<String> votes) => HouseholdDishWish(
        id: 'alice_soup',
        recipeId: 'soup',
        recipeOwnerId: _me,
        recipeTitle: 'Rätt soup',
        votedInBy: votes,
      );
      var votes = ['bob'];
      when(
        () => wishes.wishFor(_hid, recipeOwnerId: _me, recipeId: 'soup'),
      ).thenAnswer((_) async => wish(votes));
      final soup = hold(_recipe('soup'));
      expect(await service.isMarked(soup), isFalse);
      votes = ['bob', _me];
      expect(await service.isMarked(soup), isTrue);
    });

    test('unmark also takes a mark from before the household', () async {
      when(
        () => wishes.removeMyHeart(any(), any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.unchanged);
      final soup = hold(_recipe('soup', marked: _now));
      expect(await at(() => service.isMarked(soup)), isTrue);
      expect(await service.unmark(soup), NextWeekUndo.undone);
      expect(written, [('soup', null)]);
    });
  });

  group('a dish in a week', () {
    WeeklyMenuPlanEntry entry(String recipeId, {String? owner}) =>
        WeeklyMenuPlanEntry(
          id: 'e-$recipeId',
          day: DayOfWeek.wed,
          slot: MealSlot.middag,
          recipeId: recipeId,
          recipeTitle: 'Titel',
          recipeOwnerId: owner,
        );

    test('in a household week another member\'s dish can be asked for, one '
        'without an owner cannot', () async {
      final week = WeeklyMenuPlan.emptyHousehold(householdId: _hid, date: _now);
      expect(service.canMarkEntry(week, entry('x', owner: 'bob')), isTrue);
      expect(service.canMarkEntry(week, entry('x')), isFalse);
      heart(DishWishHeartOutcome.created);
      await service.markEntry(week, entry('x', owner: 'bob'));
      verify(
        () => wishes.create(_hid, (
          ownerId: 'bob',
          recipeId: 'x',
          title: 'Titel',
        )),
      ).called(1);
    });

    test('in the own week only the own recipe can', () async {
      final week = WeeklyMenuPlan.empty(userId: _me, date: _now);
      hold(_recipe('mine'));
      expect(service.canMarkEntry(week, entry('mine')), isTrue);
      expect(service.canMarkEntry(week, entry('gone')), isFalse);
      final mark = await at(() => service.markEntry(week, entry('mine')));
      expect(mark.outcome, NextWeekMarkOutcome.marked);
      expect(written, [('mine', _now)]);
    });
  });
}
