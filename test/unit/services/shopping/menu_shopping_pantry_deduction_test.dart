/// BUT-2491: the ten rules of what the pantry takes off a list, at their
/// edges. A struck row is `covered`; a row bought in full keeps its amount and
/// may be `uncertain`, which the list never shows.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_pantry_deduction.dart';

import '../../../test_support/pantry_age_rows.dart';

AggregatedShoppingItem _need(
  String name,
  double? amount,
  String unit, {
  List<({double amount, String unit})> extra = const [],
}) => AggregatedShoppingItem(
  name: name,
  amount: amount,
  unit: unit,
  category: 'other',
  sourceCount: 1,
  extraAmounts: extra,
);

MenuShoppingPantryPass _run(
  AggregatedShoppingItem need,
  List<PantryItem> pantry, {
  Set<String> ranOut = const {},
}) => withClock(
  Clock.fixed(kPantryNow),
  () => MenuShoppingPantryDeduction.run([need], pantry, ranOut: ranOut),
);

void _expectStruck(MenuShoppingPantryPass pass) {
  expect(pass.lines, isEmpty);
  expect(pass.covered, hasLength(1));
}

void _expectBought(
  MenuShoppingPantryPass pass,
  double? amount, {
  required bool uncertain,
  MenuShoppingPantryMark mark = MenuShoppingPantryMark.none,
}) {
  final line = pass.lines.single;
  expect(line.amount, amount);
  expect(line.uncertain, uncertain);
  expect(line.mark, mark);
  expect(pass.covered, isEmpty);
}

void main() {
  final milk = _need('mjölk', 5, 'dl');

  group('rule 3: fresh food that is enough', () {
    PantryItem carton(int? daysAgo, {DateTime? expiry}) => agedRow(
      'mjölk',
      quantity: 10,
      unit: 'dl',
      daysAgo: daysAgo,
      expiry: expiry,
    );

    test('is struck on day 5', () => _expectStruck(_run(milk, [carton(5)])));

    test('on day 6 the whole amount is bought, unsure and unmarked', () {
      _expectBought(_run(milk, [carton(6)]), 5, uncertain: true);
    });

    test('is still unsure on day 14 and gone on day 15', () {
      _expectBought(_run(milk, [carton(14)]), 5, uncertain: true);
      _expectBought(_run(milk, [carton(15)]), 5, uncertain: false);
    });

    test('with no stored date it is bought, not counted as new', () {
      _expectBought(_run(milk, [carton(null)]), 5, uncertain: false);
    });

    test('a best-before date still ahead goes before the age', () {
      _expectStruck(
        _run(milk, [carton(40, expiry: DateTime(2027, 1, 1))]),
      );
    });

    test('a passed date is bought and says Kolla datum, however new', () {
      _expectBought(
        _run(milk, [carton(0, expiry: DateTime(2026, 12, 1))]),
        5,
        uncertain: false,
        mark: MenuShoppingPantryMark.checkDate,
      );
    });
  });

  test('rule 4: lasting food that is enough is struck at any age', () {
    _expectStruck(
      _run(_need('mjöl', 5, 'dl'), [
        agedRow('mjöl', quantity: 1, unit: 'l', daysAgo: 500),
      ]),
    );
    _expectStruck(
      _run(_need('mjöl', 5, 'dl'), [
        agedRow('mjöl', quantity: 1, unit: 'l', daysAgo: null),
      ]),
    );
  });

  group('rule 5: an amount that cannot be counted', () {
    test('unknown amount: struck on day 5, bought on day 6', () {
      final need = _need('mjöl', 5, 'dl');
      _expectStruck(_run(need, [agedRow('mjöl', daysAgo: 5)]));
      _expectBought(
        _run(need, [agedRow('mjöl', daysAgo: 6)]),
        5,
        uncertain: true,
      );
    });

    test('unit that does not convert never silently strikes a measured need '
        '(BUT-2786)', () {
      final need = _need('mjöl', 5, 'dl');
      _expectBought(
        _run(need, [agedRow('mjöl', quantity: 1, unit: 'kg', daysAgo: 5)]),
        5,
        uncertain: true,
      );
      _expectBought(
        _run(need, [agedRow('mjöl', quantity: 1, unit: 'kg', daysAgo: 6)]),
        5,
        uncertain: true,
      );
    });

    test('several units on one row: concrete pantry quantity never strikes '
        'it, while a recent quantity-less confirmation still does '
        '(BUT-2786)', () {
      final need = _need('smör', 100, 'g', extra: [(amount: 2, unit: 'dl')]);
      PantryItem butter(int d) =>
          agedRow('smör', quantity: 500, unit: 'g', daysAgo: d);
      _expectBought(_run(need, [butter(5)]), 100, uncertain: true);
      _expectBought(_run(need, [butter(6)]), 100, uncertain: true);
      _expectStruck(_run(need, [agedRow('smör', daysAgo: 5)]));
    });

    for (final unit in ['krm', 'tsk', 'msk']) {
      test('lasting food measured in $unit is struck at any age', () {
        _expectStruck(
          _run(_need('spiskummin', 2, unit), [
            agedRow('spiskummin', daysAgo: 500),
          ]),
        );
      });
    }

    test('fresh food measured in msk is not struck by an old row', () {
      _expectBought(
        _run(_need('grädde', 2, 'msk'), [agedRow('grädde', daysAgo: 6)]),
        2,
        uncertain: true,
      );
    });

    test('lasting food measured in spoons plus grams is not struck by an old '
        'row', () {
      final need = _need('salt', 1, 'tsk', extra: [(amount: 10, unit: 'g')]);
      _expectBought(
        _run(need, [agedRow('salt', daysAgo: 30)]),
        1,
        uncertain: true,
      );
    });

    test('a row without a needed amount is struck by any counted stock', () {
      _expectStruck(
        _run(_need('salt', null, ''), [agedRow('salt', daysAgo: 500)]),
      );
      _expectBought(
        _run(_need('mjölk', null, ''), [agedRow('mjölk', daysAgo: 6)]),
        null,
        uncertain: true,
      );
    });
  });

  group('rule 6: too little at home', () {
    PantryItem carton(int d) =>
        agedRow('mjölk', quantity: 2, unit: 'dl', daysAgo: d);

    test('through day 5 the difference is bought', () {
      final pass = _run(milk, [carton(5)]);
      expect(pass.lines.single.amount, 3);
      expect(pass.lessened, ['mjölk']);
    });

    test('from day 6 the whole amount is bought', () {
      final pass = _run(milk, [carton(6)]);
      _expectBought(pass, 5, uncertain: false);
      expect(pass.lessened, isEmpty);
    });

    test('lasting food gives the difference at any age', () {
      final pass = _run(_need('mjöl', 5, 'dl'), [
        agedRow('mjöl', quantity: 2, unit: 'dl', daysAgo: 500),
      ]);
      expect(pass.lines.single.amount, 3);
    });
  });

  group('rule 9: "Finns alltid hemma"', () {
    final staple = agedRow(
      'mjölk',
      daysAgo: 500,
      expiry: DateTime(2020),
      isStaple: true,
    );

    test('is struck whatever its age and date, and says it is a staple', () {
      final pass = _run(milk, [staple]);
      expect(pass.covered.single, (name: 'mjölk', staple: true));
    });

    test('cannot be said to have run out', () {
      final pass = _run(milk, [staple], ranOut: {'mjölk'});
      expect(pass.lines, isEmpty);
      expect(pass.usedUp, isEmpty);
    });
  });

  group('rule 10: several rows age one by one', () {
    test('only the recent row is counted', () {
      final pass = _run(milk, [
        agedRow('mjölk', id: 'old', quantity: 9, unit: 'dl', daysAgo: 6),
        agedRow('mjölk', id: 'new', quantity: 2, unit: 'dl', daysAgo: 1),
      ]);
      expect(pass.lines.single.amount, 3);
    });

    test('two recent rows are added together', () {
      _expectStruck(
        _run(milk, [
          agedRow('mjölk', id: 'a', quantity: 3, unit: 'dl', daysAgo: 5),
          agedRow('mjölk', id: 'b', quantity: 2, unit: 'dl', daysAgo: 1),
        ]),
      );
    });
  });

  group('"Slut"', () {
    test('buys the row in full and gives every pantry row behind it', () {
      final rows = [
        agedRow('mjölk', id: 'a', quantity: 9, unit: 'dl'),
        agedRow('mjölk', id: 'b', daysAgo: 20),
      ];
      final pass = _run(milk, rows, ranOut: {'mjölk'});
      expect(pass.lines.single.amount, 5);
      expect(pass.usedUp, rows);
      expect(pass.covered, isEmpty);
    });

    test('a name that was not said to have run out keeps its rows', () {
      final pass = _run(
        milk,
        [agedRow('mjölk', quantity: 9, unit: 'dl')],
        ranOut: {'ägg'},
      );
      _expectStruck(pass);
      expect(pass.usedUp, isEmpty);
    });
  });

  group('BUT-2786: mixed units and unit mismatch regressions', () {
    test('2 dl + 1 cup milk against 1 dl recent milk merges and deducts to '
        '3.37 dl instead of striking the row', () {
      Recipe milkRecipe(String id, double amount, String unit) => Recipe(
        core: RecipeCore(
          id: id,
          title: id,
          description: '',
          ingredients: ['$amount $unit mjölk'],
          structuredIngredients: [
            RecipeIngredient(
              amount: amount,
              unit: unit,
              name: 'mjölk',
              raw: '$amount $unit mjölk',
            ),
          ],
          instructions: const ['x'],
          mealType: 'Middag',
        ),
        type: RecipeType.personal,
      );

      final aggregated = MenuShoppingAggregator.aggregateForMerge([
        (recipe: milkRecipe('r1', 2, 'dl'), factor: 1),
        (recipe: milkRecipe('r2', 1, 'cup'), factor: 1),
      ]).items;
      expect(aggregated, hasLength(1));
      expect(aggregated.single.unit, 'dl');
      expect(aggregated.single.amount, closeTo(4.37, 1e-9));
      expect(aggregated.single.extraAmounts, isEmpty);

      final pass = _run(aggregated.single, [
        agedRow('mjölk', quantity: 1, unit: 'dl', daysAgo: 1),
      ]);
      expect(pass.covered, isEmpty);
      expect(pass.lessened, ['mjölk']);
      expect(pass.lines, hasLength(1));
      expect(pass.lines.single.unit, 'dl');
      expect(pass.lines.single.amount, closeTo(3.37, 1e-9));
    });

    test('multi-unit row (2 dl + 1 förp) against 1 dl recent milk is kept in '
        'full rather than silently struck', () {
      final need = _need('mjölk', 2, 'dl', extra: [(amount: 1, unit: 'förp')]);
      final pass = _run(need, [
        agedRow('mjölk', quantity: 1, unit: 'dl', daysAgo: 1),
      ]);
      _expectBought(pass, 2, uncertain: true);
      expect(pass.lines.single.extraAmounts, [(amount: 1.0, unit: 'förp')]);
    });

    test('unit mismatch (500 g tomatoes vs 1 st recent tomato) leaves 500 g '
        'to buy', () {
      final need = _need('tomater', 500, 'g');
      final pass = _run(need, [
        agedRow('tomater', quantity: 1, unit: 'st', daysAgo: 1),
      ]);
      _expectBought(pass, 500, uncertain: true);
      expect(pass.lines.single.unit, 'g');
    });

    test('unit mismatch beside partial convertible stock deducts only the '
        'compatible amount', () {
      final need = _need('tomater', 500, 'g');
      final pass = _run(need, [
        agedRow('tomater', id: 'pcs', quantity: 1, unit: 'st', daysAgo: 1),
        agedRow('tomater', id: 'g', quantity: 200, unit: 'g', daysAgo: 1),
      ]);
      expect(pass.covered, isEmpty);
      expect(pass.lessened, ['tomater']);
      expect(pass.lines.single.amount, closeTo(300, 1e-9));
    });

    test('amount-less "salt" stays covered by recent pantry stock', () {
      _expectStruck(
        _run(_need('salt', null, ''), [
          agedRow('salt', quantity: 1, unit: 'förp', daysAgo: 1),
        ]),
      );
      _expectStruck(
        _run(_need('salt', null, ''), [agedRow('salt', daysAgo: 1)]),
      );
    });
  });
}
