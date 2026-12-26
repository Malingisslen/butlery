/// The week a row on the household's list was written for (del 4).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';

ShoppingItemOrigin _origin(String recipeId) => ShoppingItemOrigin(
  recipeId: recipeId,
  recipeName: 'Rätt $recipeId',
  amount: 1,
  unit: 'st',
);

void main() {
  group('week on the household list', () {
    final base = ShoppingItemOrigins.of([_origin('r1')]);

    test('a week survives a write and a read', () {
      final stored = base.withWeek('2026-W51').toMap();

      expect(stored['week'], '2026-W51');
      expect(ShoppingItemOrigins.fromMap(stored)!.week, '2026-W51');
    });

    test('a row with no week stores no week key', () {
      expect(base.toMap().containsKey('week'), isFalse);
      expect(ShoppingItemOrigins.fromMap(base.toMap())!.week, isNull);
    });

    test('a value that is not a week key is dropped on read and on set', () {
      for (final bad in [
        '2026-W5',
        '26-W51',
        '2026-51',
        ' 2026-W51',
        '2026-W51\n',
      ]) {
        final raw = {...base.toMap(), 'week': bad};
        expect(ShoppingItemOrigins.fromMap(raw)!.week, isNull, reason: bad);
        expect(base.withWeek(bad).week, isNull, reason: bad);
      }
      expect(
        ShoppingItemOrigins.fromMap({...base.toMap(), 'week': 5})!.week,
        isNull,
      );
    });

    test('joining two rows keeps the week either side had, the first one '
        'winning', () {
      final w51 = base.withWeek('2026-W51');
      final w52 = base.withWeek('2026-W52');

      expect(ShoppingItemOrigins.join(w51, base)!.week, '2026-W51');
      expect(ShoppingItemOrigins.join(base, w52)!.week, '2026-W52');
      expect(ShoppingItemOrigins.join(w51, w52)!.week, '2026-W51');
    });

    test('two origins that differ only in week are not equal', () {
      expect(base.withWeek('2026-W51'), isNot(base.withWeek('2026-W52')));
      expect(base.withWeek('2026-W51'), isNot(base));
      expect(base.withWeek('2026-W51'), base.withWeek('2026-W51'));
      expect(
        base.withWeek('2026-W51').hashCode,
        base.withWeek('2026-W51').hashCode,
      );
    });
  });

  group('weeks sent together (BUT-2548)', () {
    ShoppingItemOrigin dish(String id, String week) => ShoppingItemOrigin(
      recipeId: id,
      recipeName: id,
      day: DayOfWeek.tue,
      week: week,
    );
    final both =
        ShoppingItemOrigins.of([
          dish('a', '2026-W53'),
          dish('b', '2027-W01'),
        ]).withWeeks(
          week: '2026-W53',
          lastWeek: '2027-W01',
          sent: ShoppingWeeks.of('2026-W53', '2027-W01'),
        );

    test('survive a write and a read, and only a dish in another week than '
        'the row\'s stores its own', () {
      final stored = both.toMap();
      expect(stored['week'], '2026-W53');
      expect(stored['lastWeek'], '2027-W01');
      expect(stored['sent'], {'from': '2026-W53', 'to': '2027-W01'});
      expect(
        [for (final e in stored['entries'] as List) (e as Map)['week']],
        [null, '2027-W01'],
      );
      expect(ShoppingItemOrigins.fromMap(stored), both);
    });

    test('a row for one week on its own is stored as before', () {
      final one = ShoppingItemOrigins.of([
        dish('a', '2026-W53'),
      ]).withWeek('2026-W53').toMap();
      expect(one.keys, isNot(contains('lastWeek')));
      expect(one.keys, isNot(contains('sent')));
      expect(
        ((one['entries'] as List).single as Map).keys,
        isNot(contains('week')),
      );
    });

    test(
      'a last week before the first, too far off or not a week is dropped',
      () {
        for (final bad in ['2026-W52', '2028-W01', '2027-W54', 5, null]) {
          final read = ShoppingItemOrigins.fromMap({
            ...both.toMap(),
            'lastWeek': bad,
          })!;
          expect(read.lastWeek, isNull, reason: '$bad');
          expect(ShoppingItemOrigins.weeksOf(read)!.keys, ['2026-W53']);
        }
        expect(
          ShoppingItemOrigins.fromMap({
            ...both.toMap(),
            'sent': {'from': '2020-W01', 'to': '2027-W01'},
          })!.sent,
          isNull,
          reason: 'a long range would make the next sync read every week in it',
        );
      },
    );

    test('a row that names no week is for its list\'s', () {
      final none = ShoppingItemOrigins.of(const []);
      expect(ShoppingItemOrigins.weeksOf(none), isNull);
      expect(
        ShoppingItemOrigins.weeksOf(null, listWeek: '2026-W53')!.keys,
        ['2026-W53'],
      );
    });

    test('withoutWeeks leaves no week on the row or its dishes', () {
      final none = both.withoutWeeks();
      expect(
        none,
        ShoppingItemOrigins.of([
          for (final id in ['a', 'b'])
            ShoppingItemOrigin(
              recipeId: id,
              recipeName: id,
              day: DayOfWeek.tue,
            ),
        ]),
      );
    });

    test('a dish keeps its week when the row\'s first week changes', () {
      final later = both.withWeeks(week: '2027-W01');
      expect([for (final e in later.entries) e.week], ['2026-W53', null]);
    });

    test('an edit of the row keeps them', () {
      final row = UnifiedShoppingItem(name: 'lök', amount: 3, origins: both);
      expect(row.copyWith(amount: 5).origins, both);
    });
  });
}
