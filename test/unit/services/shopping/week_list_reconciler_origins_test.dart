/// BUT-2485: a row's dishes follow the week. Moving, swapping or taking off a
/// dish rewrites the rows it touches, at most once each, and never makes a
/// row read as changed by the user; a row the user changed keeps their amount.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

const _plan = ShoppingRowOrigin.plan;

ShoppingItemOrigin _dish(String id, DayOfWeek day, double amount) =>
    ShoppingItemOrigin(
      recipeId: id,
      recipeName: id,
      day: day,
      meal: ShoppingOriginMeal.middag,
      amount: amount,
      unit: 'g',
    );

/// A row as the week writes it now: the sum of its dishes' amounts.
UnifiedShoppingItem _row(
  String id,
  String name,
  List<ShoppingItemOrigin> dishes, {
  ShoppingRowPantryMark? mark,
}) => UnifiedShoppingItem(
  id: id,
  name: name,
  amount: dishes.fold(0, (n, d) => n + d.amount!),
  unit: 'g',
  origins: ShoppingItemOrigins.of(dishes),
  pantryMark: mark,
);

/// What an earlier sync left on the list.
UnifiedShoppingItem _written(
  String id,
  String name,
  List<ShoppingItemOrigin> dishes, {
  ShoppingRowPantryMark? mark,
}) => WeekListReconciler.stamp([
  _row(id, name, dishes, mark: mark),
], _plan).single;

PersonalMergeWrite _sync(
  List<UnifiedShoppingItem> onList,
  List<UnifiedShoppingItem> fresh,
) => WeekListReconciler.reconcile(
  listRows: onList,
  fresh: WeekListReconciler.stamp(fresh, _plan),
  origin: _plan,
);

void main() {
  final gryta = _dish('gryta', DayOfWeek.mon, 300);
  final tacos = _dish('tacos', DayOfWeek.wed, 200);

  test('the fingerprint does not read the dishes or the pantry mark', () {
    final row = _row('a', 'kyckling', [gryta]);

    expect(
      WeekListReconciler.fingerprint(
        row.copyWith(
          origins: ShoppingItemOrigins.of([tacos]),
          pantryMark: ShoppingRowPantryMark.checkDate,
        ),
      ),
      WeekListReconciler.fingerprint(row),
    );
  });

  test('a changed swap is not in the fingerprint, and rewrites an untouched '
      'row once (V-104)', () {
    ShoppingItemOrigin dish(String? insteadOf) => ShoppingItemOrigin(
      recipeId: 'kaka',
      recipeName: 'Kaka',
      day: DayOfWeek.mon,
      amount: 50,
      unit: 'g',
      insteadOf: insteadOf,
    );
    final onList = _written('m', 'margarin', [dish('smör')]);
    expect(
      WeekListReconciler.fingerprint(onList),
      WeekListReconciler.fingerprint(_row('n', 'margarin', [dish(null)])),
    );

    final write = _sync(
      [onList],
      [
        _row('n', 'margarin', [dish(null)]),
      ],
    );
    expect(write.update.single.id, 'm');
    expect(write.update.single.origins!.insteadOf, isNull);
    expect(
      _sync(write.update, [
        _row('x', 'margarin', [dish(null)]),
      ]).isEmpty,
      isTrue,
    );
  });

  test('a dish moved to another day rewrites each row it touches once, '
      'in one write, and leaves the others alone', () {
    final onList = [
      _written('kyckling', 'kyckling', [gryta]),
      _written('lok', 'lök', [gryta, tacos]),
      _written('ris', 'ris', [tacos]),
    ];
    final moved = _dish('gryta', DayOfWeek.fri, 300);

    final write = _sync(onList, [
      _row('n1', 'kyckling', [moved]),
      _row('n2', 'lök', [moved, tacos]),
      _row('n3', 'ris', [tacos]),
    ]);

    expect(write.add, isEmpty);
    expect(write.remove, isEmpty);
    expect(write.update.map((r) => r.id), ['kyckling', 'lok']);
    for (final row in write.update) {
      expect(row.origins!.entries.first.day, DayOfWeek.fri);
      expect(
        WeekListReconciler.isUntouched(row),
        isTrue,
        reason: 'the move is the week\'s change, not the user\'s',
      );
    }
    expect(write.update.first.amount, 300, reason: 'the amount is unchanged');

    expect(
      _sync(
        [...write.update, onList[2]],
        [
          _row('x1', 'kyckling', [moved]),
          _row('x2', 'lök', [moved, tacos]),
          _row('x3', 'ris', [tacos]),
        ],
      ).isEmpty,
      isTrue,
      reason: 'the next sync of the same week writes nothing',
    );
  });

  test('a dish swapped for another with the same amounts updates the dishes '
      'on the row', () {
    final onList = [
      _written('lok', 'lök', [gryta]),
    ];
    final soppa = _dish('soppa', DayOfWeek.mon, 300);

    final write = _sync(onList, [
      _row('n', 'lök', [soppa]),
    ]);

    expect(write.update.single.id, 'lok');
    expect(write.update.single.origins!.entries.single.recipeId, 'soppa');
  });

  test('a dish taken off: its own row comes off, a row it shared keeps the '
      'other dish', () {
    final onList = [
      _written('kyckling', 'kyckling', [gryta]),
      _written('lok', 'lök', [gryta, tacos]),
    ];

    final write = _sync(onList, [
      _row('n', 'lök', [tacos]),
    ]);

    expect(write.remove.map((r) => r.id), ['kyckling']);
    expect(write.update.single.id, 'lok');
    expect(write.update.single.amount, 200);
    expect(write.update.single.origins!.entries.map((o) => o.recipeId), [
      'tacos',
    ]);
  });

  test('a row the user changed keeps their amount and its dishes when a dish '
      'moves', () {
    final changed = _written('lok', 'lök', [gryta]).copyWith(amount: 900);
    final moved = _dish('gryta', DayOfWeek.fri, 300);

    final write = _sync(
      [changed],
      [
        _row('n', 'lök', [moved]),
      ],
    );

    expect(write.isEmpty, isTrue);
  });

  test('a changed pantry mark on an untouched row is rewritten', () {
    final onList = [
      _written('lok', 'lök', [gryta]),
    ];

    final write = _sync(onList, [
      _row('n', 'lök', [gryta], mark: ShoppingRowPantryMark.maybeAtHome),
    ]);

    expect(write.update.single.pantryMark, ShoppingRowPantryMark.maybeAtHome);

    final cleared = _sync(write.update, [
      _row('n', 'lök', [gryta]),
    ]);
    expect(cleared.update.single.pantryMark, isNull);
  });

  test('a row written before rows carried dishes is upgraded in one write: '
      'its "N recept" note goes and its dishes come', () {
    final legacy = WeekListReconciler.stamp([
      UnifiedShoppingItem(
        id: 'old',
        name: 'lök',
        amount: 500,
        unit: 'g',
        note: '2 recept · Kanske hemma',
      ),
    ], _plan).single;
    expect(WeekListReconciler.isUntouched(legacy), isTrue);

    final write = _sync(
      [legacy],
      [
        _row('n', 'lök', [
          gryta,
          tacos,
        ], mark: ShoppingRowPantryMark.maybeAtHome),
      ],
    );

    final upgraded = write.update.single;
    expect(upgraded.id, 'old');
    expect(upgraded.note, isNull);
    expect(upgraded.origins!.dishCount, 2);
    expect(upgraded.pantryMark, ShoppingRowPantryMark.maybeAtHome);
    expect(WeekListReconciler.isUntouched(upgraded), isTrue);
  });

  test('a row written before rows carried dishes, with no note, is upgraded '
      'too', () {
    final legacy = WeekListReconciler.stamp([
      UnifiedShoppingItem(id: 'old', name: 'lök', amount: 300, unit: 'g'),
    ], _plan).single;

    final write = _sync(
      [legacy],
      [
        _row('n', 'lök', [gryta]),
      ],
    );

    expect(write.update.single.origins!.entries.single.recipeId, 'gryta');
  });

  test('a bought row keeps its dishes as they were', () {
    final bought = _written(
      'lok',
      'lök',
      [gryta],
    ).copyWith(bought: true, lastModifiedByUserId: 'u');

    final write = _sync(
      [bought],
      [
        _row('n', 'lök', [_dish('gryta', DayOfWeek.sun, 300)]),
      ],
    );

    expect(write.isEmpty, isTrue);
  });
}
