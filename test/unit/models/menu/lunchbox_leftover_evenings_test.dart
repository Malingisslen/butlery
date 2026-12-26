/// BUT-2540: the leftover evenings on the personal weekly menu.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

import '../../services/menu/leftover_dinner_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;

void main() {
  group('the dinner mark', () {
    test('survives a round trip', () {
      for (final mark in LeftoverDinner.values) {
        final box = eveningFrom(_mon, dinner: mark);

        expect(box.toMap()['dinner'], mark.name);
        expect(Lunchbox.fromMap(box.toMap()).dinner, mark);
      }
    });

    test('an unknown value reads as none, and none is not written', () {
      final box = Lunchbox.fromMap({
        ...eveningFrom(_mon).toMap(),
        'dinner': 'frozen',
      });

      expect(box.dinner, isNull);
      expect(box.fromDay, _mon);
      expect(box.toMap().containsKey('dinner'), isFalse);
    });

    test('only a marked box at middag is a leftover evening', () {
      final week = leftoverWeek(
        middagar: {_mon: 'stew'},
        boxes: {
          middagAt(_tue): eveningFrom(_mon, dinner: null),
          middagAt(_wed): eveningFrom(_mon),
          BoxSlots.lunch(_tue): eveningFrom(_mon),
        },
      );

      expect(week.leftoverEvenings.keys, [_wed]);
    });
  });

  group('the dish of an evening', () {
    final week = leftoverWeek(
      middagar: {_mon: 'stew', _tue: 'soup'},
      boxes: {middagAt(_wed): eveningFrom(_mon)},
    );

    test('is its middag, on the evening, beside the dishes of the week', () {
      final dish = week.leftoverDishAt(_wed)!;

      expect(dish.recipeId, 'stew');
      expect(dish.day, _wed);
      expect(week.entries.map((e) => e.id), isNot(contains(dish.id)));
      expect(week.leftoverDishAt(_tue), isNull);
      expect(week.dishesWithEvenings.map((e) => e.recipeId), [
        'stew',
        'soup',
        'stew',
      ]);
    });

    test('is none when the middag is gone', () {
      final gone = week.copyWith(entries: const []);

      expect(gone.leftoverDishAt(_wed), isNull);
      expect(gone.dishesWithEvenings, isEmpty);
    });

    test('keeps the evening an evening when its swaps are set', () {
      final box = eveningFrom(_mon).withSwaps(const [oneVariant]);

      expect(box.dinner, LeftoverDinner.suggested);
      expect(box.swaps, const [oneVariant]);
    });
  });

  group('withoutOrphanEvenings', () {
    test('takes out an evening whose middag is gone and nothing else', () {
      final week = leftoverWeek(
        middagar: {_tue: 'soup'},
        boxes: {
          middagAt(_wed): eveningFrom(_mon),
          middagAt(DayOfWeek.thu): eveningFrom(_tue),
          middagAt(DayOfWeek.fri): eveningFrom(_mon, dinner: null),
        },
      );

      expect(
        week.withoutOrphanEvenings.lunchboxes.keys,
        unorderedEquals([middagAt(DayOfWeek.thu), middagAt(DayOfWeek.fri)]),
      );
    });
  });

  group('withEveningsBack', () {
    final evenings = {_wed: eveningFrom(_mon)};

    test('puts an evening back where its middag is and the place is free', () {
      final week = leftoverWeek(middagar: {_mon: 'stew'});

      expect(week.withEveningsBack(evenings).leftoverEvenings.keys, [_wed]);
    });

    test('leaves it out when the middag is gone', () {
      final week = leftoverWeek(middagar: {_tue: 'soup'});

      expect(week.withEveningsBack(evenings).lunchboxes, isEmpty);
    });

    test('leaves a dish planned there since', () {
      final week = leftoverWeek(middagar: {_mon: 'stew', _wed: 'soup'});

      final back = week.withEveningsBack(evenings);

      expect(back.lunchboxes, isEmpty);
      expect(back.entryAt(_wed, MealSlot.middag)!.recipeId, 'soup');
    });
  });
}
