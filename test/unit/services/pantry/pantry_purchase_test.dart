/// BUT-2491: what a check-off and the answer "Har hemma" write to the pantry
/// rows already there.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/pantry/pantry_purchase.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_pantry_deduction.dart';

import '../../../test_support/fake_field_value_platform.dart';
import '../../../test_support/pantry_age_rows.dart';

T _now<T>(T Function() run) => withClock(Clock.fixed(kPantryNow), run);

UnifiedShoppingItem _listRow(
  String name, {
  double amount = 1,
  String unit = 'st',
  List<(double?, String)>? asked,
  int extraDishes = 0,
}) => UnifiedShoppingItem(
  name: name,
  amount: amount,
  unit: unit,
  origins: asked == null
      ? null
      : ShoppingItemOrigins.of([
          for (final (i, (a, u)) in asked.indexed)
            ShoppingItemOrigin(
              recipeId: 'r$i',
              recipeName: 'Rätt $i',
              day: DayOfWeek.values[i % 7],
              amount: a,
              unit: u,
            ),
          // Past the cap, so `more` is above zero.
          for (var i = 0; i < extraDishes; i++)
            ShoppingItemOrigin(
              recipeId: 'extra$i',
              recipeName: 'Extra $i',
              amount: 1,
              unit: unit,
            ),
        ]),
);

PantryRowChange? _checkOff(UnifiedShoppingItem item, List<PantryItem> pantry) =>
    _now(() => PantryPurchase.checkOff(item, pantry, kPantryNow));

List<PantryRowChange> _confirm(
  UnifiedShoppingItem item,
  List<PantryItem> pantry,
) => _now(() => PantryPurchase.confirm(item, pantry, kPantryNow));

/// The week's next deduction over the pantry [changes] left.
MenuShoppingPantryPass _nextList(
  String name,
  double amount,
  String unit,
  List<PantryRowChange> changes,
) => _now(
  () => MenuShoppingPantryDeduction.run(
    [
      AggregatedShoppingItem(
        name: name,
        amount: amount,
        unit: unit,
        category: 'other',
        sourceCount: 1,
      ),
    ],
    [for (final c in changes) c.after!],
  ),
);

void main() {
  setUpAll(installFakeFieldValuePlatform);

  group('check-off of lasting food measured in spoons (rule 7)', () {
    test('is kept without an amount', () {
      for (final unit in ['krm', 'tsk', 'msk']) {
        expect(
          PantryPurchase.keepsNoAmount(_listRow('spiskummin', unit: unit)),
          isTrue,
          reason: unit,
        );
      }
      expect(
        PantryPurchase.keepsNoAmount(_listRow('grädde', unit: 'msk')),
        isFalse,
      );
      expect(
        PantryPurchase.keepsNoAmount(_listRow('mjöl', unit: 'dl')),
        isFalse,
      );
    });

    test('a row without an amount gets the date only, never 2 tsk', () {
      final row = agedRow('spiskummin', daysAgo: 30);
      final change = _checkOff(
        _listRow('spiskummin', amount: 2, unit: 'tsk'),
        [row],
      )!;
      expect(change.changes, {
        'addedAt': Timestamp.fromDate(kPantryNow),
      });
      expect(change.after!.quantity, isNull);
    });

    test('a row with a known amount keeps it', () {
      final row = agedRow(
        'spiskummin',
        quantity: 3,
        unit: 'msk',
        daysAgo: 30,
      );
      final change = _checkOff(
        _listRow('spiskummin', amount: 2, unit: 'tsk'),
        [row],
      )!;
      expect(change.changes.keys, ['addedAt']);
      expect(change.after!.quantity, 3);
    });

    test('a row without an amount is preferred over one with', () {
      final change = _checkOff(
        _listRow('spiskummin', amount: 2, unit: 'tsk'),
        [
          agedRow('spiskummin', id: 'known', quantity: 3, unit: 'tsk'),
          agedRow('spiskummin', id: 'unknown'),
        ],
      )!;
      expect(change.itemId, 'unknown');
    });
  });

  group('check-off of fresh food (rule 8)', () {
    final bought = _listRow('mjölk', amount: 1, unit: 'l');
    PantryItem carton(int daysAgo, {DateTime? expiry}) => agedRow(
      'mjölk',
      quantity: 3,
      unit: 'l',
      daysAgo: daysAgo,
      expiry: expiry,
    );

    test('through day 5 the purchase is added to what was there', () {
      final change = _checkOff(bought, [carton(5)])!;
      expect(change.after!.quantity, 4);
      expect(change.changes['quantity'], isA<FieldValue>());
    });

    test('from day 6 it replaces the old amount', () {
      final change = _checkOff(bought, [carton(6)])!;
      expect(change.after!.quantity, 1);
      expect(change.changes['quantity'], 1.0);
      expect(change.after!.addedAt, kPantryNow);
    });

    test('a passed date replaces the amount and takes the date off', () {
      final change = _checkOff(bought, [
        carton(1, expiry: DateTime(2026, 12, 1)),
      ])!;
      expect(change.after!.quantity, 1);
      expect(change.after!.expiryDate, isNull);
      expect(change.changes.keys, contains('expiryDate'));
    });

    test('an item with no row there is a new row', () {
      expect(_checkOff(bought, [agedRow('ägg', quantity: 6)]), isNull);
    });

    test('lasting food bought long ago is added to as before', () {
      final change = _checkOff(_listRow('mjöl', amount: 2, unit: 'kg'), [
        agedRow('mjöl', quantity: 1, unit: 'kg', daysAgo: 400),
      ])!;
      expect(change.after!.quantity, 3);
    });
  });

  group('"Har hemma" (confirm)', () {
    test('need 5, have 3 and the list says 2: the pantry is raised to 5 and '
        'the next list does not bring it back', () {
      final changes = _confirm(
        _listRow('mjölk', amount: 2, unit: 'dl', asked: [(5, 'dl')]),
        [agedRow('mjölk', quantity: 3, unit: 'dl', daysAgo: 1)],
      );

      expect(changes.single.after!.quantity, 5);
      expect(changes.single.amount, 2);
      final next = _nextList('mjölk', 5, 'dl', changes);
      expect(next.lines, isEmpty);
    });

    test('the need is converted into the list row\'s unit and the raise into '
        'the pantry row\'s', () {
      final changes = _confirm(
        _listRow(
          'mjölk',
          amount: 2,
          unit: 'dl',
          asked: [(300, 'ml'), (2, 'dl')],
        ),
        [agedRow('mjölk', quantity: 0.3, unit: 'l', daysAgo: 1)],
      );

      expect(changes.single.after!.quantity, closeTo(0.5, 1e-9));
    });

    test('with more dishes than the row keeps, the need is what is shown on '
        'top of what was counted', () {
      final changes = _confirm(
        _listRow(
          'mjölk',
          amount: 2,
          unit: 'dl',
          asked: [for (var i = 0; i < 8; i++) (1, 'dl')],
          extraDishes: 2,
        ),
        [agedRow('mjölk', quantity: 3, unit: 'dl', daysAgo: 1)],
      );

      expect(changes.single.after!.quantity, 5);
    });

    test('old fresh stock was not counted, so it is not added to the '
        'need', () {
      final changes = _confirm(
        _listRow(
          'mjölk',
          amount: 5,
          unit: 'dl',
          asked: [(null, 'dl')],
        ),
        [agedRow('mjölk', quantity: 3, unit: 'dl', daysAgo: 20)],
      );

      expect(changes.single.after!.quantity, 5);
      expect(_nextList('mjölk', 5, 'dl', changes).lines, isEmpty);
    });

    test('a row already big enough only gets the date', () {
      final changes = _confirm(
        _listRow('mjölk', amount: 2, unit: 'dl', asked: [(2, 'dl')]),
        [agedRow('mjölk', quantity: 9, unit: 'dl', daysAgo: 30)],
      );

      expect(changes.single.changes.keys, ['addedAt']);
      expect(changes.single.after!.quantity, 9);
    });

    test('a passed date is taken off', () {
      final changes = _confirm(_listRow('mjölk', amount: 0, unit: ''), [
        agedRow('mjölk', quantity: 1, unit: 'l', expiry: DateTime(2026)),
      ]);

      expect(changes.single.after!.expiryDate, isNull);
      expect(changes.single.changes.keys, contains('expiryDate'));
    });

    test('every row of the item is confirmed and only the first is '
        'raised', () {
      final changes = _confirm(
        _listRow('mjölk', amount: 3, unit: 'dl', asked: [(5, 'dl')]),
        [
          agedRow('mjölk', id: 'a', quantity: 1, unit: 'dl', daysAgo: 20),
          agedRow('mjölk', id: 'b', quantity: 1, unit: 'dl', daysAgo: 1),
          agedRow('ägg', quantity: 1),
        ],
      );

      expect([for (final c in changes) c.itemId], ['a', 'b']);
      expect(
        [for (final c in changes) c.after!.addedAt],
        [
          kPantryNow,
          kPantryNow,
        ],
      );
      expect([for (final c in changes) c.after!.quantity], [4, 1]);
    });

    test('a row nobody can count is confirmed without an amount and covers '
        'the next list', () {
      final changes = _confirm(
        _listRow('mjölk', amount: 5, unit: 'dl', asked: [(5, 'dl')]),
        [agedRow('mjölk', daysAgo: 20)],
      );

      expect(changes.single.after!.quantity, isNull);
      expect(_nextList('mjölk', 5, 'dl', changes).lines, isEmpty);
    });

    test('an item not in the pantry has no rows to confirm', () {
      expect(_confirm(_listRow('mjölk'), []), isEmpty);
    });
  });
}
