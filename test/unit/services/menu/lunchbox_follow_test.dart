/// Step 3c: a lunchbox made from the week's middag follows that middag when
/// it moves, gets another middag when it no longer comes before the lunch,
/// and is removed when there is none.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/user_service.dart';

import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;
const _thu = DayOfWeek.thu;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;

WeeklyMenuPlanEntry _middag(DayOfWeek day, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

WeeklyMenuPlan _week(
  List<WeeklyMenuPlanEntry> entries, {
  Map<BoxSlot, Lunchbox> boxes = const {},
}) => WeeklyMenuPlan(
  id: 'p',
  userId: 'u',
  weekStartDate: DateTime(2026, 6, 8),
  entries: entries,
  lunchboxes: boxes,
  createdAt: DateTime(2026, 6, 8),
  updatedAt: DateTime(2026, 6, 8),
);

Lunchbox _leftovers(DayOfWeek from, {int portions = 1}) => Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: from,
  portions: portions,
  takerIds: const ['m1'],
);

Recipe _recipe(String id, {int portions = 4}) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: const [],
    instructions: const ['x'],
    mealType: 'Middag',
    portions: portions,
  ),
  type: RecipeType.personal,
);

/// Recipes marked "Passar som matlåda" in these tests.
const _suits = {'gryta', 'soppa'};
bool _suitsLunchbox(String id) => _suits.contains(id);

LunchboxFollowResult _follow(WeeklyMenuPlan before, WeeklyMenuPlan after) =>
    LunchboxFollow.apply(
      before: before,
      after: after,
      suitsLunchbox: _suitsLunchbox,
    );

void main() {
  // Only the in-memory edits are used here; neither collaborator is called.
  final service = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUserService(),
  );

  group('a middag moves', () {
    test('the box follows when the middag still comes before the lunch', () {
      final before = _week(
        [_middag(_wed, 'tacos')],
        boxes: {BoxSlots.lunch(_fri): _leftovers(_wed, portions: 3)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _mon,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      expect(result.followed, {BoxSlots.lunch(_fri): _mon});
      final box = result.plan.lunchboxes[BoxSlots.lunch(_fri)]!;
      expect(box.fromDay, _mon);
      expect(box.portions, 3, reason: 'the box keeps its count');
      expect(box.takerIds, ['m1'], reason: 'and who takes it');
      expect(box.recipeIdIn(result.plan), 'tacos');
    });

    test('two middagar that swap days each keep their box', () {
      final before = _week(
        [_middag(_mon, 'tacos'), _middag(_tue, 'pizza')],
        boxes: {
          BoxSlots.lunch(_wed): _leftovers(_mon),
          BoxSlots.lunch(_thu): _leftovers(_tue),
        },
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _tue,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      expect(
        result.plan.lunchboxes[BoxSlots.lunch(_wed)]!.recipeIdIn(result.plan),
        'tacos',
      );
      expect(
        result.plan.lunchboxes[BoxSlots.lunch(_thu)]!.recipeIdIn(result.plan),
        'pizza',
      );
      expect(result.followed, {
        BoxSlots.lunch(_wed): _tue,
        BoxSlots.lunch(_thu): _mon,
      });
    });

    test('moved past the lunch with nothing in reach, the box is removed', () {
      final before = _week(
        [
          _middag(_mon, 'gryta'),
          _middag(_wed, 'tacos'),
          _middag(_thu, 'pizza'),
        ],
        boxes: {BoxSlots.lunch(_fri): _leftovers(_thu)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-pizza',
        toDay: _sat,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      // Monday is four days before Friday, too far for a new source; so the
      // marked middag is out of reach and the day before is empty.
      expect(result.removed, {BoxSlots.lunch(_fri)});
      expect(result.plan.lunchboxes, isEmpty);
    });

    test('a marked middag within three days wins over the day before', () {
      final before = _week(
        [
          _middag(_tue, 'gryta'),
          _middag(_wed, 'tacos'),
          _middag(_thu, 'pizza'),
        ],
        boxes: {BoxSlots.lunch(_fri): _leftovers(_thu)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-pizza',
        toDay: _sat,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      expect(result.newSource, {BoxSlots.lunch(_fri): _tue});
      expect(
        result.plan.lunchboxes[BoxSlots.lunch(_fri)]!.recipeIdIn(result.plan),
        'gryta',
      );
    });

    test('without a marked middag the day before is taken', () {
      final before = _week(
        [_middag(_tue, 'tacos'), _middag(_thu, 'pizza')],
        boxes: {BoxSlots.lunch(_wed): _leftovers(_tue)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _thu,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      // Tacos swapped onto Thursday and pizza onto Tuesday: pizza is now the
      // middag the day before Wednesday.
      expect(
        result.plan.lunchboxes[BoxSlots.lunch(_wed)]!.recipeIdIn(result.plan),
        'pizza',
      );
    });

    test('a middag moved to övrigt leaves the box to a new source', () {
      final before = _week(
        [_middag(_mon, 'soppa'), _middag(_tue, 'tacos')],
        boxes: {BoxSlots.lunch(_wed): _leftovers(_tue)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _tue,
        toSlot: MealSlot.ovrigt,
      );

      final result = _follow(before, after);

      expect(result.newSource, {BoxSlots.lunch(_wed): _mon});
    });

    test('a box whose middag moves further back keeps it however far', () {
      final before = _week(
        [_middag(_thu, 'tacos')],
        boxes: {BoxSlots.lunch(_sat): _leftovers(_thu)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _mon,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      expect(result.followed, {BoxSlots.lunch(_sat): _mon});
    });

    test('an edit that touches no source returns the week itself', () {
      final before = _week(
        [_middag(_mon, 'tacos'), _middag(_thu, 'pizza')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-pizza',
        toDay: _fri,
        toSlot: MealSlot.middag,
      );

      final result = _follow(before, after);

      expect(identical(result.plan, after), isTrue);
      expect(result.isEmpty, isTrue);
    });
  });

  group('a middag is removed or replaced', () {
    test('removed, the box gets the day before', () {
      final before = _week(
        [_middag(_mon, 'tacos'), _middag(_tue, 'pizza')],
        boxes: {BoxSlots.lunch(_wed): _leftovers(_mon)},
      );
      final after = service.removeEntry(plan: before, entryId: 'e-tacos');

      final result = _follow(before, after);

      expect(result.newSource, {BoxSlots.lunch(_wed): _tue});
    });

    test('removed with no middag before, the box is removed', () {
      final before = _week(
        [_middag(_mon, 'tacos'), _middag(_fri, 'pizza')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );
      final after = service.removeEntry(plan: before, entryId: 'e-tacos');

      final result = _follow(before, after);

      expect(result.removed, {BoxSlots.lunch(_tue)});
      expect(result.plan.lunchboxes, isEmpty);
    });

    test('"Byt rätt" keeps the day, so the box holds the new dish', () {
      final before = _week(
        [_middag(_mon, 'tacos')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );
      final after = service.addEntry(
        plan: before,
        day: _mon,
        slot: MealSlot.middag,
        recipe: _recipe('pizza'),
      );

      final result = _follow(before, after);

      expect(result.isEmpty, isTrue);
      expect(
        result.plan.lunchboxes[BoxSlots.lunch(_tue)]!.recipeIdIn(result.plan),
        'pizza',
      );
    });

    test('a box from the fridge is never touched', () {
      final stock = Lunchbox.fromStock(
        MealBox(
          id: 'b1',
          recipeId: 'chili',
          recipeTitle: 'Chili',
          location: MealBoxLocation.fridge,
          storedOn: DateTime(2026, 6, 7),
          count: 2,
        ),
      );
      final before = _week(
        [_middag(_mon, 'tacos')],
        boxes: {BoxSlots.lunch(_tue): stock},
      );
      final after = service.removeEntry(plan: before, entryId: 'e-tacos');

      final result = _follow(before, after);

      expect(result.isEmpty, isTrue);
      expect(result.plan.lunchboxes[BoxSlots.lunch(_tue)], same(stock));
    });
  });

  group('the new source decides the allergen check and the shopping', () {
    test('the box is checked as the new middag and cooks it bigger', () {
      final before = _week(
        [_middag(_mon, 'tacos'), _middag(_tue, 'pizza')],
        boxes: {BoxSlots.lunch(_wed): _leftovers(_mon, portions: 2)},
      );
      final after = service.moveEntry(
        plan: before,
        entryId: 'e-tacos',
        toDay: _thu,
        toSlot: MealSlot.middag,
      );

      final plan = _follow(before, after).plan;

      // The allergen marks resolve a box's dish through recipeIdIn.
      expect(plan.lunchboxes[BoxSlots.lunch(_wed)]!.recipeIdIn(plan), 'pizza');
      final recipes = {'tacos': _recipe('tacos'), 'pizza': _recipe('pizza')};
      final shopping = LunchboxShoppingPortions.of(plan, (id) => recipes[id]);
      expect(shopping.extraMiddagPortions, {_tue: 2});
    });
  });

  group('moving a box', () {
    test('goes to another lunch after its middag', () {
      final week = _week(
        [_middag(_mon, 'tacos')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );

      final moved = service.moveLunchbox(
        plan: week,
        fromDay: _tue,
        toDay: _thu,
      );

      expect(moved.lunchboxes.keys, [BoxSlots.lunch(_thu)]);
      expect(moved.lunchboxes[BoxSlots.lunch(_thu)]!.fromDay, _mon);
    });

    test('is refused on or before the day of its middag', () {
      final week = _week(
        [_middag(_wed, 'tacos')],
        boxes: {BoxSlots.lunch(_thu): _leftovers(_wed)},
      );

      expect(
        identical(
          service.moveLunchbox(plan: week, fromDay: _thu, toDay: _wed),
          week,
        ),
        isTrue,
      );
      expect(
        identical(
          service.moveLunchbox(plan: week, fromDay: _thu, toDay: _mon),
          week,
        ),
        isTrue,
      );
    });

    test('swaps with a lunch dish there', () {
      final lunch = WeeklyMenuPlanEntry(
        id: 'e-sallad',
        day: _fri,
        slot: MealSlot.lunch,
        recipeId: 'sallad',
        recipeTitle: 'sallad',
      );
      final week = _week(
        [_middag(_mon, 'tacos'), lunch],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );

      final moved = service.moveLunchbox(
        plan: week,
        fromDay: _tue,
        toDay: _fri,
      );

      expect(moved.lunchboxes.keys, [BoxSlots.lunch(_fri)]);
      expect(moved.entryAt(_tue, MealSlot.lunch)?.id, 'e-sallad');
      expect(moved.entryAt(_fri, MealSlot.lunch), isNull);
    });

    test('swaps with another box, unless that one would land before its '
        'middag', () {
      final week = _week(
        [_middag(_mon, 'tacos'), _middag(_wed, 'pizza')],
        boxes: {
          BoxSlots.lunch(_tue): _leftovers(_mon),
          BoxSlots.lunch(_fri): _leftovers(_wed),
        },
      );

      // Friday's box (from Wednesday) cannot take Tuesday's lunch.
      expect(
        identical(
          service.moveLunchbox(plan: week, fromDay: _tue, toDay: _fri),
          week,
        ),
        isTrue,
      );

      final ok = _week(
        [_middag(_mon, 'tacos'), _middag(_tue, 'pizza')],
        boxes: {
          BoxSlots.lunch(_wed): _leftovers(_mon),
          BoxSlots.lunch(_fri): _leftovers(_tue),
        },
      );
      final swapped = service.moveLunchbox(
        plan: ok,
        fromDay: _wed,
        toDay: _fri,
      );
      expect(swapped.lunchboxes[BoxSlots.lunch(_fri)]!.fromDay, _mon);
      expect(swapped.lunchboxes[BoxSlots.lunch(_wed)]!.fromDay, _tue);
    });

    test('a lunch dish dropped on a box swaps with it', () {
      final lunch = WeeklyMenuPlanEntry(
        id: 'e-sallad',
        day: _fri,
        slot: MealSlot.lunch,
        recipeId: 'sallad',
        recipeTitle: 'sallad',
      );
      final week = _week(
        [_middag(_mon, 'tacos'), lunch],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );

      final moved = service.moveEntry(
        plan: week,
        entryId: 'e-sallad',
        toDay: _tue,
        toSlot: MealSlot.lunch,
      );

      expect(moved.entryAt(_tue, MealSlot.lunch)?.id, 'e-sallad');
      expect(moved.lunchboxes.keys, [BoxSlots.lunch(_fri)]);
    });

    test('a middag dropped on a box lunch swaps with it: the box takes the '
        'middag\'s meal and the dish the lunch', () {
      final week = _week(
        [_middag(_mon, 'tacos'), _middag(_fri, 'pizza')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );

      final moved = service.moveEntry(
        plan: week,
        entryId: 'e-pizza',
        toDay: _tue,
        toSlot: MealSlot.lunch,
      );

      expect(moved.lunchboxes.keys, [(day: _fri, slot: MealSlot.middag)]);
      expect(moved.entryAt(_tue, MealSlot.lunch)?.id, 'e-pizza');
      expect(moved.entryAt(_fri, MealSlot.middag), isNull);
    });

    test('a middag dropped on a box lunch is refused when the box would land '
        'on or before the middag it is made from', () {
      final week = _week(
        [_middag(_mon, 'tacos')],
        boxes: {BoxSlots.lunch(_tue): _leftovers(_mon)},
      );

      final moved = service.moveEntry(
        plan: week,
        entryId: 'e-tacos',
        toDay: _tue,
        toSlot: MealSlot.lunch,
      );

      expect(identical(moved, week), isTrue);
    });
  });

  // BUT-2546: the app picks the new middag itself, so it is one known to be
  // what the guests on the box's day need.
  group('a box eaten on a party\'s day', () {
    final recipes = {
      for (final r in [
        wishRecipe('gryta', nuts: TriState.contains),
        wishRecipe('soppa', nuts: TriState.unknown),
        safeDish,
        nutDish,
      ])
        r.id: r,
    };

    WeeklyMenuPlan party(
      List<WeeklyMenuPlanEntry> dinners, {
      Set<String> needs = nutFree,
      Map<BoxSlot, Lunchbox> boxes = const {},
    }) => partyWeek(
      entries: dinners,
      parties: {_sat: needs},
    ).copyWith(lunchboxes: boxes);

    DayOfWeek? source(WeeklyMenuPlan plan, {bool read = true}) =>
        LunchboxFollow.sourceFor(
          plan,
          _sat,
          suitsLunchbox: _suitsLunchbox,
          recipeFor: read ? (id) => recipes[id] : null,
        );

    test('passes over dishes with nuts or nobody has checked, for one known '
        'to be free', () {
      final dinners = [
        _middag(_wed, 'gryta'),
        _middag(_thu, 'soppa'),
        _middag(_fri, 'safe'),
      ];

      expect(source(party(dinners)), _fri);
      expect(source(party(dinners), read: false), isNull);
      expect(source(party(dinners, needs: const {})), _thu);
    });

    test('is removed when no middag before it is known to be free', () {
      final before = party(
        [_middag(_fri, 'safe'), _middag(_thu, 'gryta')],
        boxes: {BoxSlots.lunch(_sat): _leftovers(_fri)},
      );
      final after = before.copyWith(entries: [_middag(_thu, 'gryta')]);

      final result = LunchboxFollow.apply(
        before: before,
        after: after,
        suitsLunchbox: _suitsLunchbox,
        recipeFor: (id) => recipes[id],
      );

      expect(result.plan.lunchboxes, isEmpty);
    });
  });
}
