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
