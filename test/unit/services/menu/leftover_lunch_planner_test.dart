/// Step 3c: the suggested week fills the chosen lunch days the fridge and
/// freezer left open with extra portions of a middag, and may swap two new
/// middagar so one that suits a lunchbox comes before a lunch day.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/leftover_lunch_planner.dart';

import '../../../test_support/party_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;
const _thu = DayOfWeek.thu;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;

/// Monday 2026-06-08.
final _weekStart = DateTime(2026, 6, 8);
final _sunBefore = DateTime(2026, 6, 7, 18);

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
  weekStartDate: _weekStart,
  entries: entries,
  lunchboxes: boxes,
  createdAt: _weekStart,
  updatedAt: _weekStart,
);

const _suits = {'gryta', 'soppa'};
bool _suitsLunchbox(String id) => _suits.contains(id);

Map<DayOfWeek, Lunchbox> _plan(
  WeeklyMenuPlan week,
  Set<DayOfWeek> days, {
  DateTime? today,
  Set<String> unsafe = const {},
  int Function(DayOfWeek day)? portionsFor,
}) => LeftoverLunchPlanner.plan(
  week: week,
  days: days,
  today: today ?? _sunBefore,
  suitsLunchbox: _suitsLunchbox,
  isSafe: (middag, _) => !unsafe.contains(middag.recipeId),
  portionsFor: portionsFor ?? (_) => 1,
);

void main() {
  group('plan', () {
    // meny-inkop 3d: with a usual week, some days have no middag at all.
    test('a week with days without middag takes its source only from a day '
        'that has one', () {
      final week = _week([_middag(_mon, 'tacos'), _middag(_thu, 'pizza')]);

      final boxes = _plan(week, {_tue, _wed, _fri});

      expect(boxes[_tue]!.fromDay, _mon);
      expect(boxes[_fri]!.fromDay, _thu);
      for (final box in boxes.values) {
        expect(box.recipeIdIn(week), isNotNull);
      }
    });

    test('a chosen day gets the marked middag within three days', () {
      final week = _week([
        _middag(_mon, 'gryta'),
        _middag(_tue, 'tacos'),
        _middag(_wed, 'pizza'),
      ]);

      final boxes = _plan(week, {_thu});

      expect(boxes[_thu]!.fromDay, _mon);
      expect(boxes[_thu]!.source, LunchboxSource.leftovers);
      expect(boxes[_thu]!.recipeIdIn(week), 'gryta');
    });

    test('without a marked middag the day before is taken', () {
      final week = _week([_middag(_tue, 'tacos'), _middag(_wed, 'pizza')]);

      expect(_plan(week, {_thu})[_thu]!.fromDay, _wed);
    });

    test('a day already filled from the fridge, or with a lunch dish, is '
        'left alone', () {
      const stock = Lunchbox(
        source: LunchboxSource.prepDay,
        recipeId: 'chili',
        recipeTitle: 'Chili',
      );
      final week = _week(
        [
          _middag(_mon, 'tacos'),
          _middag(_tue, 'pizza'),
          const WeeklyMenuPlanEntry(
            id: 'e-sallad',
            day: _wed,
            slot: MealSlot.lunch,
            recipeId: 'sallad',
            recipeTitle: 'sallad',
          ),
        ],
        boxes: {BoxSlots.lunch(_tue): stock},
      );

      final boxes = _plan(week, {_tue, _wed});

      expect(boxes, isEmpty);
    });

    test('Monday has no middag before it in the week', () {
      final week = _week([_middag(_mon, 'tacos')]);

      expect(_plan(week, {_mon}), isEmpty);
    });

    test('a middag that is not safe as that lunch gives no box', () {
      final week = _week([_middag(_mon, 'tacos')]);

      expect(_plan(week, {_tue}, unsafe: {'tacos'}), isEmpty);
    });

    test('a middag cooked before today is never the source', () {
      final week = _week([_middag(_mon, 'gryta'), _middag(_wed, 'pizza')]);
      // Wednesday morning: Monday's gryta is past and cannot be cooked
      // bigger, so Thursday takes Wednesday's pizza.
      final boxes = _plan(week, {_thu}, today: DateTime(2026, 6, 10, 8));

      expect(boxes[_thu]!.fromDay, _wed);
    });

    test('the number of boxes is what the caller gives, at least one', () {
      final week = _week([_middag(_mon, 'tacos'), _middag(_wed, 'pizza')]);

      final boxes = _plan(
        week,
        {_tue, _thu},
        portionsFor: (day) => day == _tue ? 3 : 0,
      );

      expect(boxes[_tue]!.portions, 3);
      expect(boxes[_thu]!.portions, 1);
    });
  });

  group('preferSuitableMiddags', () {
    WeeklyMenuPlan prefer(
      WeeklyMenuPlan week,
      Set<DayOfWeek> days, {
      Set<String>? movable,
      bool Function(WeeklyMenuPlanEntry middag, DayOfWeek day)? canMoveTo,
    }) => LeftoverLunchPlanner.preferSuitableMiddags(
      week: week,
      days: days,
      today: _sunBefore,
      movableIds: movable ?? {for (final e in week.entries) e.id},
      suitsLunchbox: _suitsLunchbox,
      canMoveTo: canMoveTo ?? (_, _) => true,
    );

    test('brings a marked middag to the day before a lunch day', () {
      final week = _week([
        _middag(_mon, 'tacos'),
        _middag(_tue, 'pizza'),
        _middag(_sat, 'gryta'),
      ]);

      final swapped = prefer(week, {_wed});

      expect(swapped.entryAt(_tue, MealSlot.middag)?.recipeId, 'gryta');
      expect(swapped.entryAt(_sat, MealSlot.middag)?.recipeId, 'pizza');
    });

    test('leaves the week when a marked middag already serves the day', () {
      final week = _week([_middag(_mon, 'gryta'), _middag(_sat, 'soppa')]);

      expect(identical(prefer(week, {_wed}), week), isTrue);
    });

    test('never moves a middag that is not movable', () {
      final week = _week([_middag(_tue, 'pizza'), _middag(_sat, 'gryta')]);

      final kept = prefer(week, {_wed}, movable: {'e-pizza'});

      expect(identical(kept, week), isTrue);
    });

    test('never moves a dish where the caller says it may not go', () {
      final week = _week([_middag(_tue, 'pizza'), _middag(_sat, 'gryta')]);

      final kept = prefer(
        week,
        {_wed},
        canMoveTo: (middag, day) =>
            !(middag.recipeId == 'pizza' && day == _sat),
      );

      expect(identical(kept, week), isTrue);
    });

    test('does not swap when it would leave another lunch day unserved', () {
      // Gryta on Tuesday serves Wednesday; moving it to Friday would serve
      // Saturday but cost Wednesday, so nothing is gained.
      final week = _week([
        _middag(_tue, 'gryta'),
        _middag(_fri, 'pizza'),
        _middag(_thu, 'tacos'),
      ]);

      final kept = prefer(week, {_wed, _sat});

      expect(kept.entryAt(_tue, MealSlot.middag)?.recipeId, 'gryta');
    });
  });

  test('a chosen lunch on a party\'s day gets leftovers only from a middag '
      'known to be what the guests need', () {
    Map<DayOfWeek, Lunchbox> plan(Recipe friday) => LeftoverLunchPlanner.plan(
      week: partyWeek(
        entries: [_middag(_fri, friday.id)],
        parties: {_sat: nutFree},
      ),
      days: {_sat},
      today: DateTime(2099, 1, 4, 18),
      suitsLunchbox: _suitsLunchbox,
      isSafe: (_, _) => true,
      portionsFor: (_) => 1,
      recipeFor: (_) => friday,
    );

    expect(plan(safeDish)[_sat]?.fromDay, _fri);
    expect(plan(nutDish), isEmpty);
    expect(plan(unknownDish), isEmpty);
  });
}
