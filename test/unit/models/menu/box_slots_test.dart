/// A lunchbox can stand at lunch, middag or övrigt (meny-inkop, 2026-11-30):
/// the codec between a meal and its key in the week's `lunchboxes` map, and
/// how a box and the dishes of a meal trade places when it is put or moved.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

const _prep = Lunchbox(
  source: LunchboxSource.prepDay,
  recipeId: 'r-prep',
  recipeTitle: 'Matlåda',
  takerIds: ['a'],
);
const _suggested = Lunchbox(
  source: LunchboxSource.suggestion,
  recipeId: 'r-sugg',
  recipeTitle: 'Förslag',
);
const _fromWed = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: DayOfWeek.wed,
);
const _fromTue = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: DayOfWeek.tue,
);

BoxSlot _at(DayOfWeek day, MealSlot slot) => (day: day, slot: slot);

WeeklyMenuPlanEntry _dish(DayOfWeek day, MealSlot slot, String recipeId) =>
    WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

WeeklyMenuPlan _week({
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<BoxSlot, Lunchbox> boxes = const {},
}) => WeeklyMenuPlan(
  id: 'u1_2026-W02',
  userId: 'u1',
  weekStartDate: DateTime.utc(2026, 1, 5),
  entries: entries,
  createdAt: DateTime.utc(2026, 1, 5),
  updatedAt: DateTime.utc(2026, 1, 5),
  lunchboxes: boxes,
);

/// Where each dish stands. An entry's `==` compares only its id, so a moved
/// dish equals itself and the comparison must read the place instead.
List<String> _places(WeeklyMenuPlan plan) => [
  for (final e in plan.entries) '${e.id}@${e.day.name}.${e.slot.name}',
];

void main() {
  group('BoxSlots codec', () {
    test('keyOf names lunch by the bare weekday and the other meals by '
        'weekday_meal, 21 distinct keys', () {
      final expected = [
        for (final d in _days) ...[d, '${d}_middag', '${d}_ovrigt'],
      ];

      expect(BoxSlots.all.map(BoxSlots.keyOf).toList(), expected);
      expect(expected.toSet(), hasLength(21));
    });

    test('parse gives back the meal every key was made from', () {
      for (final at in BoxSlots.all) {
        expect(BoxSlots.parse(BoxSlots.keyOf(at)), at);
      }
    });

    test('parse refuses a key no meal writes', () {
      for (final key in [
        'mon_lunch',
        'mon_',
        'x_middag',
        'mon_Middag',
        '',
        'Mon',
        'mon_middag_',
        'someday',
      ]) {
        expect(BoxSlots.parse(key), isNull, reason: key);
      }
    });

    test('parseAll skips a key that is not a meal instead of moving its box '
        'onto another meal', () {
      final parsed = Lunchbox.parseAll({
        'mon': _prep.toMap(),
        'mon_lunch': _suggested.toMap(),
        'mon_': _suggested.toMap(),
        'x_middag': _suggested.toMap(),
        'mon_Middag': _suggested.toMap(),
        'tue_middag': 'not a map',
        'wed_ovrigt': _suggested.toMap(),
      });

      expect(parsed.keys.toSet(), {
        _at(DayOfWeek.mon, MealSlot.lunch),
        _at(DayOfWeek.wed, MealSlot.ovrigt),
      });
      expect(parsed[_at(DayOfWeek.mon, MealSlot.lunch)]!.recipeId, 'r-prep');
      expect(parsed[_at(DayOfWeek.mon, MealSlot.middag)], isNull);
    });

    test('a week saved with only weekday keys (before boxes could stand at '
        'other meals) is written back byte for byte', () {
      final stored = {
        'mon': _prep.toMap(),
        'wed': _suggested.toMap(),
        'sun': _fromWed.toMap(),
      };

      final back = Lunchbox.serializeAll(Lunchbox.parseAll(stored));

      expect(jsonEncode(back), jsonEncode(stored));
      expect(back.keys, ['mon', 'wed', 'sun']);
    });

    test('a box at middag and one at övrigt survive the week document', () {
      final plan = _week(
        boxes: {
          _at(DayOfWeek.tue, MealSlot.middag): _prep,
          _at(DayOfWeek.tue, MealSlot.ovrigt): _suggested,
        },
      );

      final back = WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());

      expect(
        (plan.toFirestore()['lunchboxes'] as Map).keys,
        unorderedEquals(['tue_middag', 'tue_ovrigt']),
      );
      expect(back.boxAt(DayOfWeek.tue, MealSlot.middag)!.recipeId, 'r-prep');
      expect(back.boxAt(DayOfWeek.tue, MealSlot.ovrigt)!.recipeId, 'r-sugg');
      expect(back.boxAt(DayOfWeek.tue, MealSlot.lunch), isNull);
    });
  });

  group('a box and the dishes of its meal', () {
    final lunchDish = _dish(DayOfWeek.mon, MealSlot.lunch, 'lunch');
    final middagDish = _dish(DayOfWeek.mon, MealSlot.middag, 'middag');
    final ovrigtA = _dish(DayOfWeek.mon, MealSlot.ovrigt, 'fika');
    final ovrigtB = _dish(DayOfWeek.mon, MealSlot.ovrigt, 'bulle');
    final otherDay = _dish(DayOfWeek.tue, MealSlot.middag, 'tuesday');

    test('withBox at middag takes that middag dish out and leaves the '
        'lunch, övrigt and other days alone', () {
      final week = _week(
        entries: [lunchDish, middagDish, ovrigtA, otherDay],
      );

      final next = week.withBox(_at(DayOfWeek.mon, MealSlot.middag), _prep);

      expect(_places(next), [
        'e-lunch@mon.lunch',
        'e-fika@mon.ovrigt',
        'e-tuesday@tue.middag',
      ]);
      expect(next.boxAt(DayOfWeek.mon, MealSlot.middag), _prep);
      expect(next.boxAt(DayOfWeek.mon, MealSlot.lunch), isNull);
    });

    test('withBox at övrigt keeps every övrigt dish and the other meals', () {
      final week = _week(
        entries: [lunchDish, middagDish, ovrigtA, ovrigtB],
      );

      final next = week.withBox(_at(DayOfWeek.mon, MealSlot.ovrigt), _prep);

      expect(_places(next), _places(week));
      expect(next.boxAt(DayOfWeek.mon, MealSlot.ovrigt), _prep);
    });

    test('a box at lunch or middag blocks that meal, but a box at övrigt '
        'never blocks övrigt', () {
      final week = _week(
        boxes: {
          _at(DayOfWeek.mon, MealSlot.lunch): _prep,
          _at(DayOfWeek.mon, MealSlot.middag): _prep,
          _at(DayOfWeek.mon, MealSlot.ovrigt): _suggested,
        },
      );

      expect(week.hasBoxAt(DayOfWeek.mon, MealSlot.lunch), isTrue);
      expect(week.hasBoxAt(DayOfWeek.mon, MealSlot.middag), isTrue);
      expect(week.hasBoxAt(DayOfWeek.mon, MealSlot.ovrigt), isFalse);
      expect(week.boxAt(DayOfWeek.mon, MealSlot.ovrigt), _suggested);
      expect(week.hasBoxAt(DayOfWeek.tue, MealSlot.middag), isFalse);
      expect(week.isOccupied(DayOfWeek.mon, MealSlot.ovrigt), isFalse);
      expect(week.isOccupied(DayOfWeek.mon, MealSlot.middag), isTrue);
    });
  });

  group('withBoxMoved', () {
    final lunchDish = _dish(DayOfWeek.mon, MealSlot.lunch, 'lunch');
    final middagDish = _dish(DayOfWeek.mon, MealSlot.middag, 'middag');
    final ovrigtA = _dish(DayOfWeek.mon, MealSlot.ovrigt, 'fika');
    final ovrigtB = _dish(DayOfWeek.mon, MealSlot.ovrigt, 'bulle');
    final monLunch = _at(DayOfWeek.mon, MealSlot.lunch);
    final monMiddag = _at(DayOfWeek.mon, MealSlot.middag);
    final monOvrigt = _at(DayOfWeek.mon, MealSlot.ovrigt);

    test('lunch to an empty middag moves only the box', () {
      final week = _week(boxes: {monLunch: _prep});

      final next = week.withBoxMoved(monLunch, monMiddag);

      expect(next.lunchboxes, {monMiddag: _prep});
      expect(next.entries, isEmpty);
    });

    test('lunch to a middag holding a dish gives the dish the lunch the box '
        'leaves', () {
      final week = _week(entries: [middagDish], boxes: {monLunch: _prep});

      final next = week.withBoxMoved(monLunch, monMiddag);

      expect(next.lunchboxes, {monMiddag: _prep});
      expect(_places(next), ['e-middag@mon.lunch']);
    });

    test('two boxes at different meals trade places', () {
      final tueLunch = _at(DayOfWeek.tue, MealSlot.lunch);
      final thuMiddag = _at(DayOfWeek.thu, MealSlot.middag);
      final week = _week(boxes: {tueLunch: _prep, thuMiddag: _suggested});

      final next = week.withBoxMoved(tueLunch, thuMiddag);

      expect(next.lunchboxes, {thuMiddag: _prep, tueLunch: _suggested});
    });

    test('lunch to övrigt leaves the övrigt dishes where they are and '
        'frees the lunch', () {
      final week = _week(
        entries: [ovrigtA, ovrigtB, middagDish],
        boxes: {monLunch: _prep},
      );

      final next = week.withBoxMoved(monLunch, monOvrigt);

      expect(next.lunchboxes, {monOvrigt: _prep});
      expect(_places(next), _places(week));
      expect(next.entriesAt(DayOfWeek.mon, MealSlot.ovrigt), hasLength(2));
    });

    test('a box moved from övrigt onto a lunch dish gives that dish the '
        'övrigt the box leaves', () {
      final week = _week(entries: [lunchDish], boxes: {monOvrigt: _prep});

      final next = week.withBoxMoved(monOvrigt, monLunch);

      expect(next.lunchboxes, {monLunch: _prep});
      expect(_places(next), ['e-lunch@mon.ovrigt']);
    });

    test('a box made from a middag is refused on that middag\'s day and '
        'before it, and accepted after it', () {
      final fri = _at(DayOfWeek.fri, MealSlot.lunch);
      final week = _week(boxes: {fri: _fromWed});

      for (final to in [
        _at(DayOfWeek.wed, MealSlot.lunch),
        _at(DayOfWeek.wed, MealSlot.middag),
        _at(DayOfWeek.wed, MealSlot.ovrigt),
        _at(DayOfWeek.tue, MealSlot.lunch),
      ]) {
        expect(week.canMoveBox(fri, to), isFalse, reason: '$to');
        expect(week.withBoxMoved(fri, to), same(week), reason: '$to');
      }
      expect(week.canMoveBox(fri, _at(DayOfWeek.thu, MealSlot.middag)), isTrue);
      expect(week.canMoveBox(fri, _at(DayOfWeek.thu, MealSlot.lunch)), isTrue);
    });

    test('a swap is refused when the box that would take the vacated meal '
        'would then stand on or before its middag', () {
      final tue = _at(DayOfWeek.tue, MealSlot.lunch);
      final thu = _at(DayOfWeek.thu, MealSlot.lunch);
      final week = _week(boxes: {tue: _prep, thu: _fromWed});

      expect(week.canMoveBox(tue, thu), isFalse);
      expect(week.withBoxMoved(tue, thu), same(week));
    });

    test('a box to its own meal, or a meal with no box to move, changes '
        'nothing', () {
      final week = _week(boxes: {monLunch: _prep});

      expect(week.withBoxMoved(monLunch, monLunch), same(week));
      expect(week.withBoxMoved(monMiddag, monLunch), same(week));
      expect(week.canMoveBox(monLunch, monLunch), isFalse);
    });

    group('moving back restores the week', () {
      void expectRestored(WeeklyMenuPlan week, BoxSlot from, BoxSlot to) {
        final moved = week.withBoxMoved(from, to);
        expect(moved.canMoveBox(to, from), isTrue);
        final back = moved.withBoxMoved(to, from);

        expect(
          moved.lunchboxes,
          isNot(week.lunchboxes),
          reason: 'the move itself must have changed the boxes',
        );
        expect(back.lunchboxes, week.lunchboxes);
        expect(_places(back), _places(week));
      }

      test('to an empty meal', () {
        expectRestored(
          _week(entries: [middagDish], boxes: {monLunch: _prep}),
          monLunch,
          _at(DayOfWeek.tue, MealSlot.middag),
        );
      });

      test('to a meal with a dish', () {
        final week = _week(entries: [middagDish], boxes: {monLunch: _prep});
        expect(_places(week.withBoxMoved(monLunch, monMiddag)), [
          'e-middag@mon.lunch',
        ]);
        expectRestored(week, monLunch, monMiddag);
      });

      test('onto another box', () {
        expectRestored(
          _week(
            boxes: {
              _at(DayOfWeek.tue, MealSlot.lunch): _prep,
              _at(DayOfWeek.thu, MealSlot.middag): _suggested,
            },
          ),
          _at(DayOfWeek.tue, MealSlot.lunch),
          _at(DayOfWeek.thu, MealSlot.middag),
        );
      });

      test('to övrigt among its dishes', () {
        expectRestored(
          _week(entries: [ovrigtA, ovrigtB], boxes: {monLunch: _prep}),
          monLunch,
          monOvrigt,
        );
      });

      test('a box made from a middag, moved to a later meal', () {
        expectRestored(
          _week(
            entries: [_dish(DayOfWeek.wed, MealSlot.middag, 'gryta')],
            boxes: {_at(DayOfWeek.thu, MealSlot.lunch): _fromWed},
          ),
          _at(DayOfWeek.thu, MealSlot.lunch),
          _at(DayOfWeek.sat, MealSlot.middag),
        );
      });
    });

    test('a swap between two leftover boxes is allowed when both land after '
        'their middag', () {
      final thu = _at(DayOfWeek.thu, MealSlot.lunch);
      final fri = _at(DayOfWeek.fri, MealSlot.middag);
      final week = _week(boxes: {thu: _fromWed, fri: _fromTue});

      final next = week.withBoxMoved(thu, fri);

      expect(next.lunchboxes, {fri: _fromWed, thu: _fromTue});
    });
  });
}
