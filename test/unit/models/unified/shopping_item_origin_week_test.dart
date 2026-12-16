/// The week a row on the household's list was written for (del 4).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';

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
}
