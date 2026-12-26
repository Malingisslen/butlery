/// BUT-2540: Hem's edits of a week with a leftover evening.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_move.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';

import '../../services/menu/leftover_dinner_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

/// The real plan edits over one week held in memory.
class _OneWeek extends WeeklyMenuPlanService {
  _OneWeek(this.stored)
    : super(repository: _MockRepo(), userService: _MockUserService());

  WeeklyMenuPlan stored;

  @override
  Future<WeeklyMenuPlanRead> readWeek(DateTime date) async =>
      WeeklyMenuPlanRead(plan: stored, readFailed: false);

  @override
  Future<void> save(WeeklyMenuPlan plan) async => stored = plan;
}

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;
const _fri = DayOfWeek.fri;

Recipe _dish(String id, String title, {TriState gluten = TriState.free}) =>
    leftoverRecipe(id, title).copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'gluten': gluten},
        dietaryStatus: const {},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

void main() {
  // The plan edits are pure; neither collaborator is called.
  final service = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );
  final recipes = {
    for (final r in [
      _dish('stew', 'Linsgryta'),
      _dish('soup', 'Linssoppa'),
      _dish('fish', 'Stekt fisk'),
      _dish('pizza', 'Pizza'),
      _dish('safe', 'Pizza'),
      _dish('wheat', 'Pizza', gluten: TriState.contains),
      _dish('funghi', 'Pizza').copyWith(ingredients: ['200 g champinjoner']),
    ])
      r.id: r,
  };
  const gluten = UserAllergenPreferences(
    trackedAllergens: {'gluten'},
    trackedDietary: {},
  );

  LeftoverEvenings judge({
    List<String> library = const ['safe'],
    UserAllergenPreferences prefs = UserAllergenPreferences.none,
    bool prefsFail = false,
    Map<String, Set<String>> disliked = const {},
  }) => hemLeftoverEvenings(
    service: service,
    recipeById: (id) => recipes[id],
    library: () => [for (final id in library) recipes[id]!],
    householdPrefs: () async =>
        prefsFail ? throw Exception('no household') : prefs,
    readDislikes: () async => disliked,
    householdSize: (_) => 2,
  );

  final week = leftoverWeek(
    middagar: {_mon: 'stew', _fri: 'pizza'},
    boxes: {middagAt(_wed): eveningFrom(_mon)},
  );

  /// The week Hem saves after the dish on [day] is swapped for [to], with
  /// the clock on the week's Monday.
  Future<WeeklyMenuPlan> swapped(
    LeftoverEvenings? evenings, {
    required String to,
    DayOfWeek day = _mon,
  }) => withClock(Clock.fixed(DateTime(2026, 4, 6, 17)), () {
    final changed = service.replaceEntryRecipe(
      plan: week,
      entryId: week.entryAt(day, MealSlot.middag)!.id,
      recipeId: to,
      recipeTitle: recipes[to]!.title,
    );
    final followed = LunchboxFollow.apply(
      before: week,
      after: changed,
      suitsLunchbox: (id) => ReheatRule.suits(recipes[id]!),
    );
    return hemSettled(
      evenings,
      before: week,
      after: followed.plan,
      opened: followed.opened,
      profile: () => null,
      recipeById: (id) => recipes[id],
    );
  });

  String? onWednesday(WeeklyMenuPlan plan) =>
      plan.entryAt(_wed, MealSlot.middag)?.recipeId;

  test("swapping tonight's dish for one that does not reheat puts a dish on "
      'the evening', () async {
    final saved = await swapped(judge(), to: 'fish');

    expect(saved.lunchboxes, isEmpty);
    expect(onWednesday(saved), 'safe');
  });

  test('swapping it for one that reheats keeps the evening', () async {
    final saved = await swapped(judge(), to: 'soup');

    expect(saved.leftoverEvenings.keys, [_wed]);
    expect(onWednesday(saved), isNull);
  });

  test('a dish somebody at home dislikes is not put on the evening', () async {
    final saved = await swapped(
      judge(
        library: ['funghi'],
        disliked: {
          'm': {'svamp'},
        },
      ),
      to: 'fish',
    );
    expect(onWednesday(saved), isNull);

    final liked = await swapped(judge(library: ['funghi']), to: 'fish');
    expect(onWednesday(liked), 'funghi');
  });

  test("an unreadable household's allergens take the evening out and fill "
      'nothing', () async {
    final saved = await swapped(judge(prefsFail: true), to: 'soup');

    expect(saved.lunchboxes, isEmpty);
    expect(onWednesday(saved), isNull);
  });

  test("a dish with the household's allergen is never the filler", () async {
    final none = await swapped(
      judge(library: ['wheat'], prefs: gluten),
      to: 'fish',
    );
    final one = await swapped(
      judge(library: ['wheat', 'safe'], prefs: gluten),
      to: 'fish',
    );

    expect(onWednesday(none), isNull);
    expect(onWednesday(one), 'safe');
  });

  group('with nothing to judge by', () {
    test('a changed source takes the evening out, however well the new dish '
        'reheats', () async {
      final saved = await swapped(null, to: 'soup');

      expect(saved.lunchboxes, isEmpty);
      expect(onWednesday(saved), isNull);
    });

    test('an edit elsewhere keeps it', () async {
      final saved = await swapped(null, to: 'soup', day: _fri);

      expect(saved.leftoverEvenings.keys, [_wed]);
    });
  });

  group("Hem's own writes settle the evening", () {
    late _OneWeek weeks;
    setUp(() => weeks = _OneWeek(week));

    Future<T> monday<T>(Future<T> Function() run) =>
        withClock(Clock.fixed(DateTime(2026, 4, 6, 17)), run);

    test('Stryk fills the evening, and Ångra brings back both', () async {
      final evenings = judge();
      final strike = HemDinnerStrike(
        weekOf: week.weekStartDate,
        entry: week.entryAt(_mon, MealSlot.middag)!,
        lunchboxes: week.lunchboxes,
      );
      Future<void> write({required bool undo}) => monday(
        () => hemStrikeDinner(
          weeks,
          strike,
          undo: undo,
          recipeById: (id) => recipes[id],
          profile: () => null,
          evenings: evenings,
        ),
      );

      await write(undo: false);
      expect(weeks.stored.leftoverEvenings, isEmpty);
      expect(onWednesday(weeks.stored), 'safe');

      await write(undo: true);
      expect(weeks.stored.leftoverEvenings[_wed]?.fromDay, _mon);
      expect(onWednesday(weeks.stored), isNull);
      expect(weeks.stored.entryAt(_mon, MealSlot.middag)?.recipeId, 'stew');
    });

    test('a dinner moved past its evening fills it, and Ångra brings back '
        'both', () async {
      final evenings = judge();
      final move = HemDinnerMove(
        weekOf: week.weekStartDate,
        entryId: week.entryAt(_mon, MealSlot.middag)!.id,
        title: 'Linsgryta',
        from: _mon,
        to: DayOfWeek.thu,
      );
      Future<void> write(HemDinnerMove m) => monday(
        () => hemMoveDinner(
          weeks,
          m,
          recipeById: (id) => recipes[id],
          profile: () => null,
          evenings: evenings,
        ),
      );

      await write(move);
      expect(weeks.stored.leftoverEvenings, isEmpty);
      expect(onWednesday(weeks.stored), 'safe');

      await write(move.movedTo(_mon, restore: week.lunchboxes));
      expect(weeks.stored.leftoverEvenings[_wed]?.fromDay, _mon);
      expect(onWednesday(weeks.stored), isNull);
    });

    test('Byt puts a dish on the evening the new dish cannot feed', () async {
      const stew = HemDish(recipeId: 'stew', title: 'Linsgryta');
      const fish = HemDish(recipeId: 'fish', title: 'Stekt fisk');
      await monday(
        () => hemReplaceDish(
          weeks,
          HemDishSwap(
            weekOf: week.weekStartDate,
            entryId: week.entryAt(_mon, MealSlot.middag)!.id,
            from: stew,
            to: fish,
          ),
          recipeById: (id) => recipes[id],
          profile: () => null,
          evenings: judge(),
        ),
      );

      expect(weeks.stored.leftoverEvenings, isEmpty);
      expect(onWednesday(weeks.stored), 'safe');
    });
  });
}
