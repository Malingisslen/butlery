library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/week_list_sync.dart';

import '../../../test_support/pantry_age_rows.dart';

DateTime _earlier() => clock.now().subtract(const Duration(hours: 1));

enum _List { own, household, twoWeeks }

typedef _Dish = ({String id, DayOfWeek day, double? grams});

String _line(String food, double? grams) =>
    grams == null ? food : '$grams g $food';

Recipe _recipe(String id, String food, double? grams) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: [_line(food, grams)],
    structuredIngredients: [
      RecipeIngredient(
        amount: grams,
        unit: grams == null ? '' : 'g',
        name: food,
        raw: _line(food, grams),
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

class _Week {
  _Week(this.food, {this.pantryOn = true, this.list = _List.own});

  final _List list;

  final String food;
  final bool pantryOn;
  List<UnifiedShoppingItem> rows = [];
  List<PantryItem> pantry = [];

  void sync(List<_Dish> dishes) {
    // The household's list writes its week on every row and hands them out
    // in no order.
    final week = IsoWeekUtils.weekKeyOf(kPantryNow);
    final sent = list == _List.twoWeeks
        ? SentWeeks.of(
            [
              kPantryNow,
              kPantryNow.add(const Duration(days: 7)),
            ],
            const [],
            now: kPantryNow,
          )!
        : null;
    final preview = MenuShoppingMergePlanner.preview(
      MenuShoppingSource(
        week: kPantryNow,
        placements: [
          for (final d in dishes)
            (recipe: _recipe(d.id, food, d.grams), factor: 1.0),
        ],
        slots: [
          for (final d in dishes) (day: d.day, meal: ShoppingOriginMeal.middag),
        ],
        weeks: sent == null ? null : [for (final _ in dishes) week],
        sent: sent,
        recipeCount: dishes.length,
      ).withRowsOnList(rows, listWeek: null),
      MenuShoppingPantry.read(pantry),
      MenuShoppingMergeOptions(
        mergeDuplicates: false,
        subtractPantry: pantryOn,
      ),
    );
    if (list == _List.household) rows = rows.reversed.toList();
    final write = WeekListSync(
      preview,
      listWeek: null,
      rowWeek: list == _List.household ? week : null,
    ).writeFor(rows);
    final gone = {for (final row in write.remove) row.id};
    final changed = {for (final row in write.update) row.id: row};
    rows = [
      for (final row in rows)
        if (!gone.contains(row.id)) changed[row.id] ?? row,
      ...write.add,
    ];
  }

  void tick(DayOfWeek day, {bool fillsPantry = true}) {
    final row = rows.firstWhere(
      (r) => !r.bought && r.origins!.entries.single.day == day,
    );
    rows = [
      for (final r in rows)
        if (r.id == row.id) r.copyWith(bought: true) else r,
    ];
    if (!fillsPantry) return;
    final before = pantry.fold<double>(0, (sum, p) => sum + p.quantity!);
    pantry = [
      agedRow(
        food,
        quantity: before + row.amount,
        unit: 'g',
        addedAt: clock.now(),
      ),
    ];
  }

  /// What is still to buy, by day.
  Map<DayOfWeek, double> get toBuy {
    final out = <DayOfWeek, double>{};
    for (final row in rows) {
      if (row.bought) continue;
      final day = row.origins!.entries.single.day!;
      out[day] = (out[day] ?? 0) + row.amount;
    }
    return out;
  }

  double get open => toBuy.values.fold(0, (sum, amount) => sum + amount);
}

void main() {
  final pairs = [
    for (final a in DayOfWeek.values)
      for (final b in DayOfWeek.values)
        if (a.index < b.index) (a, b),
  ];

  for (final (food, list) in [
    for (final food in ['kycklingfilé', 'gul lök'])
      for (final list in _List.values) (food, list),
  ]) {
    for (final laterFirst in [true, false]) {
      final order = laterFirst ? 'later ticked' : 'earlier ticked';

      test(
        '$food, ${list.name}, $order: the other dish stays to buy (BUT-2735)',
        () {
          for (final (a, b) in pairs) {
            final dishes = <_Dish>[
              (id: 'gryta', day: a, grams: 300),
              (id: 'wok', day: b, grams: 300),
            ];
            final week = _Week(food, list: list)..sync(dishes);
            week.tick(laterFirst ? b : a);
            final other = laterFirst ? a : b;
            week.sync(dishes);
            expect(week.toBuy, {other: 300}, reason: '$a+$b');
            week.sync(dishes);
            expect(week.toBuy, {other: 300}, reason: 'resend $a+$b');

            week.tick(other);
            week.sync(dishes);
            expect(week.toBuy, isEmpty, reason: 'both ticked $a+$b');
          }
        },
      );

      test('$food, ${list.name}, $order: the same recipe keeps its own amount '
          '(BUT-2734)', () {
        for (final pantryOn in [true, false]) {
          for (final (a, b) in pairs) {
            final dishes = <_Dish>[
              (id: 'gryta', day: a, grams: 300),
              (id: 'gryta', day: b, grams: 100),
            ];
            final week = _Week(food, pantryOn: pantryOn, list: list)
              ..sync(dishes);
            week.tick(laterFirst ? b : a, fillsPantry: pantryOn);
            final left = laterFirst ? {a: 300.0} : {b: 100.0};
            week.sync(dishes);
            expect(week.toBuy, left, reason: '$a+$b pantry $pantryOn');
            week.sync(dishes);
            expect(week.toBuy, left, reason: 'resend $a+$b');
          }
        }
      });
    }

    test(
      '$food, ${list.name}: a dish added after the tick is not covered by it',
      () {
        for (final (a, b) in pairs) {
          for (final pantryOn in [true, false]) {
            final week = _Week(food, pantryOn: pantryOn, list: list);
            final first = (id: 'gryta', day: a, grams: 300.0);
            week.sync([first]);
            week.tick(a, fillsPantry: pantryOn);
            week.sync([first, (id: 'wok', day: b, grams: 300)]);
            // Without pantry deduction too: the ticked row is the first dish's.
            expect(week.toBuy, {b: 300}, reason: '$a+$b pantry $pantryOn');
          }
        }
      },
    );

    test(
      '$food, ${list.name}: a dish moved after its tick is not bought again',
      () {
        final week = _Week(food, list: list);
        const other = (id: 'wok', day: DayOfWeek.mon, grams: 300.0);
        week.sync([other, (id: 'gryta', day: DayOfWeek.tue, grams: 300)]);
        week.tick(DayOfWeek.tue);
        week.sync([other, (id: 'gryta', day: DayOfWeek.wed, grams: 300)]);
        expect(week.toBuy, {DayOfWeek.mon: 300});
      },
    );

    test(
      '$food, ${list.name}: a bigger portion after the tick buys the difference',
      () {
        for (final pantryOn in [true, false]) {
          final week = _Week(food, pantryOn: pantryOn, list: list);
          const other = (id: 'wok', day: DayOfWeek.mon, grams: 300.0);
          week.sync([other, (id: 'gryta', day: DayOfWeek.tue, grams: 300)]);
          week.tick(DayOfWeek.tue, fillsPantry: pantryOn);
          week.sync([other, (id: 'gryta', day: DayOfWeek.tue, grams: 400)]);
          expect(
            week.toBuy,
            {DayOfWeek.mon: 300, DayOfWeek.tue: 100},
            reason: 'pantry $pantryOn',
          );
        }
      },
    );

    test(
      '$food, ${list.name}: a tick that never reached the pantry leaves the stock to the '
      'other dish',
      () {
        final week = _Week(food, list: list);
        const dishes = <_Dish>[
          (id: 'gryta', day: DayOfWeek.mon, grams: 300),
          (id: 'wok', day: DayOfWeek.tue, grams: 300),
        ];
        week.sync(dishes);
        week.tick(DayOfWeek.tue, fillsPantry: false);
        week.pantry = [
          agedRow(food, quantity: 300, unit: 'g', addedAt: _earlier()),
        ];
        week.sync(dishes);
        expect(week.open, 0);
      },
    );

    test('$food, ${list.name}: a dish swapped out after its tick covers one '
        'new dish', () {
      for (final (pantryOn, fillsPantry) in [
        (true, true),
        (true, false),
        (false, false),
        (false, true),
      ]) {
        final week = _Week(food, pantryOn: pantryOn, list: list)
          ..sync([(id: 'gryta', day: DayOfWeek.mon, grams: 300)]);
        week.tick(DayOfWeek.mon, fillsPantry: fillsPantry);
        const swapped = <_Dish>[
          (id: 'wok', day: DayOfWeek.tue, grams: 300),
          (id: 'paj', day: DayOfWeek.wed, grams: 300),
        ];
        final why = 'pantry $pantryOn, filled $fillsPantry';
        week.sync(swapped);
        expect(week.open, 300, reason: why);
        week.sync(swapped);
        expect(week.open, 300, reason: 'resend, $why');
      }
    });

    test(
      '$food, ${list.name}: stock used up covers no dish without an amount',
      () {
        for (final pantryOn in [true, false]) {
          final week = _Week(food, pantryOn: pantryOn, list: list)
            ..pantry = [
              agedRow(food, quantity: 300, unit: 'g', addedAt: _earlier()),
            ];
          week.sync([
            (id: 'gryta', day: DayOfWeek.mon, grams: 300),
            (id: 'wok', day: DayOfWeek.tue, grams: null),
          ]);
          expect(week.toBuy.keys, [
            if (!pantryOn) DayOfWeek.mon,
            DayOfWeek.tue,
          ], reason: 'pantry $pantryOn');
        }
      },
    );

    test(
      '$food, ${list.name}: food at home covers one dish, not each of them',
      () {
        final week = _Week(food, list: list)
          ..pantry = [
            agedRow(food, quantity: 300, unit: 'g', addedAt: _earlier()),
          ];
        week.sync([
          (id: 'gryta', day: DayOfWeek.mon, grams: 300),
          (id: 'wok', day: DayOfWeek.tue, grams: 300),
        ]);
        expect(week.toBuy, {DayOfWeek.tue: 300});
      },
    );
  }
}
