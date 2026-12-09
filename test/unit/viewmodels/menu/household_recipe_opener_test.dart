/// A household member opens a dish another member put in the week: read from
/// the owner, retried briefly, never read at all for a week out of the grant's
/// reach, and every failure ends in a state the calendar can say calmly.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/household_recipe_opener.dart';

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Linssoppa',
    description: '',
    ingredients: const ['x'],
    instructions: const ['y'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

void main() {
  final today = DateTime(2026, 12, 9);
  var reads = 0;
  late List<Object?> answers;

  HouseholdRecipeOpener opener() => HouseholdRecipeOpener(
    now: () => today,
    retryPause: Duration.zero,
    read: ({required ownerId, required recipeId}) async {
      expect(ownerId, 'owner');
      expect(recipeId, 'r1');
      final next = answers[reads < answers.length ? reads : answers.length - 1];
      reads++;
      if (next is Exception) throw next;
      return next as Recipe?;
    },
  );

  WeeklyMenuPlan week(DateTime date) =>
      WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: date);

  setUp(() {
    reads = 0;
    answers = [];
  });

  test('success returns the recipe and the owner, after one read', () async {
    answers = [_recipe()];
    final fetching = <bool>[];

    final outcome = await opener().open(
      plan: week(today),
      ownerId: 'owner',
      recipeId: 'r1',
      onFetching: () => fetching.add(true),
    );

    expect(outcome, isA<HouseholdRecipeOpened>());
    expect((outcome as HouseholdRecipeOpened).ownerId, 'owner');
    expect(outcome.recipe.id, 'r1');
    expect(reads, 1);
    expect(fetching, [true]);
  });

  test('a null right after the dish was added is retried twice', () async {
    answers = [null, null, _recipe()];

    final outcome = await opener().open(
      plan: week(today),
      ownerId: 'owner',
      recipeId: 'r1',
    );

    expect(outcome, isA<HouseholdRecipeOpened>());
    expect(reads, 3);
  });

  test('with the default pause the retries are spaced 1.5 s apart', () {
    fakeAsync((async) {
      answers = [null, null, _recipe()];
      final real = HouseholdRecipeOpener(
        now: () => today,
        read: ({required ownerId, required recipeId}) async {
          final next = answers[reads];
          reads++;
          return next as Recipe?;
        },
      );
      HouseholdRecipeOutcome? outcome;
      real
          .open(plan: week(today), ownerId: 'owner', recipeId: 'r1')
          .then((o) => outcome = o);

      async.flushMicrotasks();
      expect(reads, 1);
      async.elapse(const Duration(milliseconds: 1499));
      expect(reads, 1);
      async.elapse(const Duration(milliseconds: 1));
      expect(reads, 2);
      async.elapse(const Duration(milliseconds: 1500));
      expect(reads, 3);
      expect(outcome, isA<HouseholdRecipeOpened>());
    });
  });

  test('a week more than eight ISO weeks ahead is not read at all', () async {
    answers = [_recipe()];
    final fetching = <bool>[];

    final outcome = await opener().open(
      plan: week(today.add(const Duration(days: 7 * 9))),
      ownerId: 'owner',
      recipeId: 'r1',
      onFetching: () => fetching.add(true),
    );

    expect(outcome, isA<HouseholdRecipeTooFarAhead>());
    expect(reads, 0);
    expect(fetching, isEmpty);
  });

  test('exactly eight weeks ahead is still read', () async {
    answers = [_recipe()];

    final outcome = await opener().open(
      plan: week(today.add(const Duration(days: 7 * 8))),
      ownerId: 'owner',
      recipeId: 'r1',
    );

    expect(outcome, isA<HouseholdRecipeOpened>());
    expect(reads, 1);
  });

  test('null after the retries is not openable', () async {
    answers = [null];

    final outcome = await opener().open(
      plan: week(today),
      ownerId: 'owner',
      recipeId: 'r1',
    );

    expect(outcome, isA<HouseholdRecipeNotOpenable>());
    expect(reads, 3);
  });

  test('an unavailable read is a failure to retry, not "gone"', () async {
    answers = [FirebaseException(plugin: 'firestore', code: 'unavailable')];

    final outcome = await opener().open(
      plan: week(today),
      ownerId: 'owner',
      recipeId: 'r1',
    );

    expect(outcome, isA<HouseholdRecipeReadFailed>());
    expect(reads, 1);
  });

  group('foreignOwnerOf', () {
    WeeklyMenuPlanEntry entry(String? owner) => WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'Soppa',
      recipeOwnerId: owner,
    );

    test('only another member\'s recipe on a household week', () {
      final household = week(today);
      final personal = WeeklyMenuPlan.empty(userId: 'me', date: today);
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(household, entry('o'), 'me'),
        'o',
      );
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(household, entry('me'), 'me'),
        isNull,
      );
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(household, entry(null), 'me'),
        isNull,
      );
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(household, entry(''), 'me'),
        isNull,
      );
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(personal, entry('o'), 'me'),
        isNull,
      );
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(null, entry('o'), 'me'),
        isNull,
      );
    });

    test('an unknown signed-in user still reads the owner on a household', () {
      expect(
        HouseholdRecipeOpener.foreignOwnerOf(week(today), entry('o'), null),
        'o',
      );
    });
  });
}
