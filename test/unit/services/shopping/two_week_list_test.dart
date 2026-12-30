/// BUT-2548: two weeks on one shopping list. Every case runs the whole way
/// the app does: the weeks sent together, the joined source, the pantry, the
/// split and the sync into the rows the list holds.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/two_week_source.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/shopping/week_list_sync.dart';

const _w53 = '2026-W53';
const _w01 = '2027-W01';
const _w02 = '2027-W02';
final _mondays = {
  _w53: DateTime(2026, 12, 28),
  _w01: DateTime(2027, 1, 4),
  _w02: DateTime(2027, 1, 11),
};

/// Wednesday of week 53.
final _now = DateTime(2026, 12, 30, 12);

typedef _Dish = ({
  DayOfWeek day,
  double? amount,
  String unit,
  String name,
  String? recipe,
});

/// Dishes with the same [recipe] are one recipe, cooked for more or fewer.
_Dish _food(
  String name,
  DayOfWeek day,
  double? amount,
  String unit, {
  String? recipe,
}) => (day: day, amount: amount, unit: unit, name: name, recipe: recipe);

_Dish _onion(DayOfWeek day, double amount, {String? recipe}) =>
    _food('gul lök', day, amount, 'st', recipe: recipe);
_Dish _chicken(DayOfWeek day, double amount, {String? recipe}) =>
    _food('kycklingfilé', day, amount, 'g', recipe: recipe);

MenuShoppingSource _source(String week, List<_Dish> dishes) =>
    MenuShoppingSource(
      week: _mondays[week]!,
      placements: [
        for (final d in dishes)
          (
            recipe: Recipe(
              core: RecipeCore(
                id: d.recipe ?? '${d.name}-$week-${d.day.name}-${d.amount}',
                title: 'Rätt',
                description: '',
                ingredients: ['${d.amount} ${d.unit} ${d.name}'],
                structuredIngredients: [
                  RecipeIngredient(
                    amount: d.amount,
                    unit: d.unit,
                    name: d.name,
                    raw: '${d.amount} ${d.unit} ${d.name}',
                  ),
                ],
                instructions: const ['x'],
                mealType: 'Middag',
              ),
              type: RecipeType.personal,
            ),
            factor: 1,
          ),
      ],
      slots: [
        for (final d in dishes) (day: d.day, meal: ShoppingOriginMeal.middag),
      ],
      choices: [for (final _ in dishes) const []],
      recipeCount: dishes.length,
    );

PantryItem _home(
  String name,
  double? quantity, {
  String unit = 'st',
  DateTime? at,
}) => PantryItem(
  id: 'p-$name',
  ingredientName: name,
  quantity: quantity,
  unit: unit,
  location: PantryLocation.pantry,
  addedAt: at ?? _now,
  addedAtKnown: true,
);

const _pantryOff = MenuShoppingMergeOptions(subtractPantry: false);

/// Sends the weeks of [menu] named in [asked] to a list holding [rows].
({PersonalMergeWrite write, List<UnifiedShoppingItem> after}) _send(
  List<UnifiedShoppingItem> rows,
  Map<String, List<_Dish>> menu, {
  List<String> asked = const [_w53, _w01],
  List<PantryItem> pantry = const [],
  MenuShoppingMergeOptions options = const MenuShoppingMergeOptions(),
  List<UnifiedShoppingItem> otherRows = const [],
  List<UnifiedShoppingItem>? rowsAtPreview,
  DateTime? now,
}) => withClock(Clock.fixed(now ?? _now), () {
  final sent = SentWeeks.of([for (final w in asked) _mondays[w]!], rows)!;
  final source = TwoWeekSource.join([
    for (final week in sent.weeks) _source(week, menu[week] ?? const []),
  ], sent);
  final merge = MenuShoppingMergePlanner.preview(
    source.withRowsOnList(rowsAtPreview ?? rows, listWeek: _w53),
    MenuShoppingPantry.read(pantry),
    options,
  );
  final write = WeekListSync(
    merge,
    listWeek: _w53,
    otherRows: otherRows,
  ).writeFor(rows);
  final gone = {for (final row in write.remove) row.id};
  final updated = {for (final row in write.update) row.id: row};
  return (
    write: write,
    after: [
      for (final row in rows)
        if (!gone.contains(row.id)) updated[row.id] ?? row,
      ...write.add,
    ],
  );
});

UnifiedShoppingItem _tick(UnifiedShoppingItem row, {DateTime? at}) => withClock(
  Clock.fixed(at ?? _now.subtract(const Duration(minutes: 1))),
  () => row.copyWith(bought: true),
);

/// (weeks bought for, amount, ticked) of every row, in list order.
List<(String, double, bool)> _show(List<UnifiedShoppingItem> rows) => [
  for (final row in rows)
    (
      [row.origins?.week, ?row.origins?.lastWeek].join('..'),
      row.unit == 'kg' ? row.amount * 1000 : row.amount,
      row.bought,
    ),
];

void main() {
  final both = {
    _w53: [_onion(DayOfWeek.mon, 3)],
    _w01: [_onion(DayOfWeek.tue, 3)],
  };
  // Week 53 alone in the pair: only its onions are on the list.
  final onlyFirst = {..._only(both, _w53), _w01: <_Dish>[]};

  group('onion, 3 for week 53 and 3 for week 1', () {
    for (final home in [0.0, 6.0]) {
      test(
        'an increase in a purchased pair of weeks leaves just the extra, with $home at home',
        () {
          final bought = _tick(_send(const [], both).after.single);
          final more = {
            ...both,
            _w01: [_onion(DayOfWeek.tue, 7)],
          };
          final pantry = [if (home > 0) _home('gul lök', home)];
          final next = _send([bought], more, pantry: pantry);
          expect(_show(next.after), [
            ('$_w53..$_w01', 6, true),
            ('$_w53..$_w01', 4, false),
          ]);
          expect(_send(next.after, more, pantry: pantry).write.isEmpty, isTrue);
          expect(
            _send(next.after, both, pantry: pantry).write.remove.single.id,
            next.after.last.id,
          );
        },
      );
    }

    test('nothing ticked is one row for both weeks', () {
      final sent = _send(const [], both);
      expect(_show(sent.after), [('$_w53..$_w01', 6, false)]);
      expect(sent.after.single.origins!.dishCount, 2);
      expect(_send(sent.after, both).write.isEmpty, isTrue);
    });

    test('3 ticked for week 53 and at home leaves 3 for week 1', () {
      final first = _send(const [], onlyFirst).after;
      expect(_show(first), [(_w53, 3, false)]);

      final next = _send(
        [_tick(first.single)],
        both,
        pantry: [_home('gul lök', 3)],
      );
      expect(_show(next.after), [(_w53, 3, true), (_w01, 3, false)]);
      expect(
        _send(
          next.after,
          both,
          pantry: [_home('gul lök', 3)],
        ).write.isEmpty,
        isTrue,
        reason: 'sending again writes nothing',
      );
    });

    test('3 ticked for week 53 with the pantry off leaves 3 for week 1', () {
      final first = _send(const [], onlyFirst).after;
      final next = _send([_tick(first.single)], both, options: _pantryOff);
      expect(_show(next.after), [(_w53, 3, true), (_w01, 3, false)]);
    });

    test('3 ticked for week 53 and 5 at home leaves 1 for week 1', () {
      final first = _send(const [], onlyFirst).after;
      final next = _send(
        [_tick(first.single)],
        both,
        pantry: [_home('gul lök', 5)],
      );
      expect(_show(next.after), [(_w53, 3, true), (_w01, 1, false)]);
    });

    test('a purchase that never reached the pantry takes nothing of what was '
        'at home before it', () {
      final first = _send(const [], onlyFirst).after;
      final next = _send(
        [_tick(first.single)],
        both,
        pantry: [
          _home('gul lök', 2, at: _now.subtract(const Duration(days: 2))),
        ],
      );
      expect(_show(next.after), [(_w53, 3, true), (_w01, 1, false)]);
    });

    test('a row edited to 5 for week 53 stays, and week 1 gets its 3', () {
      final first = _send(const [], onlyFirst).after;
      final edited = first.single.copyWith(amount: 5);
      final next = _send([edited], both);
      expect(_show(next.after), [(_w53, 5, false), (_w01, 3, false)]);
      expect(next.write.update, isEmpty);
    });

    test('the shared row ticked leaves nothing to buy', () {
      final first = _send(const [], both).after;
      for (final pantry in [
        <PantryItem>[],
        [_home('gul lök', 6)],
      ]) {
        final next = _send([_tick(first.single)], both, pantry: pantry);
        expect(next.write.isEmpty, isTrue, reason: '${pantry.length}');
      }
    });

    test('an un-ticked row joins the other again', () {
      final first = _send(const [], onlyFirst).after;
      final split = _send([_tick(first.single)], both, options: _pantryOff);
      final unticked = [
        split.after.first.copyWith(bought: false),
        split.after.last,
      ];
      final next = _send(unticked, both, options: _pantryOff);
      expect(_show(next.after), [('$_w53..$_w01', 6, false)]);
    });

    test('a ticked row for a week that no longer needs onion does not answer '
        'for the other', () {
      final first = _send(const [], onlyFirst).after;
      final next = _send(
        [_tick(first.single)],
        {_w53: const [], _w01: both[_w01]!},
        options: _pantryOff,
      );
      expect(_show(next.after), [(_w53, 3, true), (_w01, 3, false)]);
    });

    test('a row covers only the weeks with a dish for it, so a tick does not '
        'hide a dish that comes later', () {
      final late = _send(const [], {
        _w53: const [],
        _w01: both[_w01]!,
      }).after;
      expect(_show(late), [(_w01, 3, false)]);
      final next = _send([_tick(late.single)], both, options: _pantryOff);
      expect(_show(next.after), [(_w01, 3, true), (_w53, 3, false)]);
    });
  });

  test('a jar without an amount, ticked for week 53, is not bought again for '
      'week 1', () {
    const cumin = 'spiskummin';
    final menu = {
      _w53: [_food(cumin, DayOfWeek.mon, 2, 'tsk')],
      _w01: [_food(cumin, DayOfWeek.mon, 1, 'tsk')],
    };
    final first = _send(const [], _only(menu, _w53)).after;
    final next = _send(
      [_tick(first.single)],
      menu,
      pantry: [_home(cumin, null)],
    );
    expect(next.write.isEmpty, isTrue);
  });

  test('with "Slå samman dubbletter" off each dish keeps its row and its '
      'week', () {
    const apart = MenuShoppingMergeOptions(
      mergeDuplicates: false,
      subtractPantry: false,
    );
    final first = _send(const [], both, options: apart).after;
    expect(
      _show(first),
      unorderedEquals([(_w53, 3.0, false), (_w01, 3.0, false)]),
    );
    final ticked = [
      for (final row in first) row.origins!.week == _w53 ? _tick(row) : row,
    ];
    expect(_send(ticked, both, options: apart).write.isEmpty, isTrue);
  });

  test('rice at home is taken off once over both weeks', () {
    _Dish rice(double g) => _food('ris', DayOfWeek.mon, g, 'g');
    final sent = _send(
      const [],
      {
        _w53: [rice(800)],
        _w01: [rice(700)],
      },
      pantry: [_home('ris', 1, unit: 'kg')],
    );
    expect(sent.after.single.unit, 'kg');
    expect(sent.after.single.amount, closeTo(0.5, 1e-6));
  });

  group('fresh food', () {
    final chicken = {
      _w53: [_chicken(DayOfWeek.sun, 600)],
      _w01: [_chicken(DayOfWeek.mon, 500), _chicken(DayOfWeek.sat, 400)],
    };

    test('is one row for each week and purchase, stamped with the pair', () {
      final sent = _send(const [], chicken).after;
      expect(
        [for (final row in sent) (row.origins!.week, row.origins!.part)],
        [(_w53, 2), (_w01, 1), (_w01, 2)],
      );
      for (final row in sent) {
        expect(row.origins!.sent!.keys, [_w53, _w01]);
        expect(row.origins!.lastWeek, isNull);
      }
    });

    test('ticked in one week leaves the other week\'s as they are', () {
      final sent = _send(const [], chicken).after;
      final ticked = [_tick(sent.first), ...sent.skip(1)];
      expect(
        _send(
          ticked,
          chicken,
          pantry: [_home('kycklingfilé', 600, unit: 'g')],
        ).write.isEmpty,
        isTrue,
      );
    });

    test('a dish moved to the next week is bought there', () {
      final sent = _send(const [], _only(chicken, _w53)).after;
      final next = _send(
        [_tick(sent.single)],
        {
          _w53: const [],
          _w01: [_chicken(DayOfWeek.mon, 600)],
        },
        options: _pantryOff,
      );
      expect(_show(next.after), [(_w53, 600, true), (_w01, 600, false)]);
    });
  });

  group('the weeks sent together', () {
    final three = {
      ...both,
      _w02: [_onion(DayOfWeek.wed, 2)],
    };

    test('week 53 and 1, then 1 and 2, keeps the food for week 53', () {
      final first = _send(const [], both).after;
      final next = _send(first, three, asked: [_w01, _w02]);
      expect(_show(next.after), [('$_w53..$_w02', 8, false)]);
      expect(next.after.single.id, first.single.id);
      expect(next.after.single.origins!.sent!.keys, [_w53, _w01, _w02]);
    });

    test('one of them asked for alone still sends both', () {
      final first = _send(const [], both).after;
      expect(_send(first, both, asked: [_w01]).write.isEmpty, isTrue);
    });

    test('an ended week is not bought again, and its rows are left', () {
      final menu = {
        _w53: [_onion(DayOfWeek.mon, 3), _chicken(DayOfWeek.mon, 500)],
        _w01: [_onion(DayOfWeek.tue, 3)],
      };
      final first = _send(const [], menu).after;
      final next = _send(first, menu, asked: [_w01], now: DateTime(2027, 1, 5));
      expect(
        _show(next.after),
        unorderedEquals([(_w01, 3.0, false), (_w53, 500.0, false)]),
      );
      expect(next.write.remove, isEmpty);
    });

    test('a settled week between two others leaves a row on each side', () {
      final middle = _send(const [], _only(both, _w01), asked: [_w01, _w02]);
      final next = _send(
        [_tick(middle.after.single)],
        three,
        asked: [
          _w53,
          _w01,
          _w02,
        ],
        options: _pantryOff,
      );
      expect(_show(next.after), [
        (_w01, 3, true),
        (_w53, 3, false),
        (_w02, 2, false),
      ]);
    });
  });

  test('a tick between the preview and the write counts', () {
    final onList = _send(const [], both).after;
    final grown = {
      _w53: both[_w53]!,
      _w01: [_onion(DayOfWeek.tue, 4)],
    };
    final next = _send(
      [_tick(onList.single)],
      grown,
      rowsAtPreview: onList,
      options: _pantryOff,
    );
    expect(next.write.update, isEmpty);
    expect(next.write.remove, isEmpty);
    expect(_show(next.after), [
      ('$_w53..$_w01', 6, true),
      ('$_w53..$_w01', 1, false),
    ]);
  });

  test('what is ticked on the other week list is not bought again', () {
    final other = UnifiedShoppingItem(
      id: 'other',
      name: 'gul lök',
      amount: 3,
      unit: 'st',
      origins: ShoppingItemOrigins.of(const []).withWeeks(week: _w01),
    );
    final ticked = _tick(
      WeekListReconciler.stamp([other], ShoppingRowOrigin.plan).single,
    );
    final sent = _send(
      const [],
      both,
      otherRows: [ticked],
      options: _pantryOff,
    );
    expect(_show(sent.after), [(_w53, 3, false)]);
  });

  group('one recipe more than once, a row for each dish, one row ticked on the '
      'other week list', () {
    const apart = MenuShoppingMergeOptions(
      mergeDuplicates: false,
      subtractPantry: false,
    );
    for (final (food, dish) in [('gul lök', _onion), ('kyckling', _chicken)]) {
      _Dish of(DayOfWeek day, double amount) =>
          dish(day, amount, recipe: 'grytan');

      /// What is left to buy when the row for [bought] was ticked on the list
      /// week 1 had, made from [planned], and the menu is now [now].
      List<(DayOfWeek?, double)> left({
        required List<_Dish> planned,
        required _Dish bought,
        List<_Dish>? now,
      }) {
        final other = _send(
          const [],
          {_w01: planned},
          asked: [_w01, _w02],
          options: apart,
        ).after;
        final ticked = [
          for (final row in other)
            if (row.origins!.entries.single case final entry)
              entry.day == bought.day && entry.amount == bought.amount
                  ? _tick(row)
                  : row,
        ];
        expect(ticked.where((row) => row.bought), hasLength(1));
        final sent = _send(
          const [],
          {_w01: now ?? planned},
          otherRows: ticked,
          options: apart,
        ).after;
        return [
          for (final row in sent) (row.origins!.entries.single.day, row.amount),
        ];
      }

      test('$food: the tick answers for its own day, not the earlier one', () {
        final planned = [of(DayOfWeek.mon, 300), of(DayOfWeek.tue, 100)];
        expect(left(planned: planned, bought: planned.last), [
          (DayOfWeek.mon, 300.0),
        ]);
      });

      test('$food: named twice in one dish, the tick answers for its own '
          'line', () {
        final planned = [of(DayOfWeek.mon, 300), of(DayOfWeek.mon, 100)];
        expect(left(planned: planned, bought: planned.last), [
          (DayOfWeek.mon, 300.0),
        ]);
      });

      test('$food: a dish moved to another day is not bought again', () {
        final planned = [of(DayOfWeek.mon, 300)];
        expect(
          left(
            planned: planned,
            bought: planned.single,
            now: [of(DayOfWeek.wed, 300)],
          ),
          isEmpty,
        );
      });

      test('$food: a moved dish that now needs more is bought', () {
        final planned = [of(DayOfWeek.mon, 100)];
        expect(
          left(
            planned: planned,
            bought: planned.single,
            now: [of(DayOfWeek.wed, 300)],
          ),
          [(DayOfWeek.wed, 300.0)],
        );
      });

      test('$food: a dish taken off the menu answers for one other, and the '
          'dish that is left keeps its own', () {
        final planned = [of(DayOfWeek.mon, 300), of(DayOfWeek.tue, 300)];
        expect(
          left(
            planned: planned,
            bought: planned.first,
            now: [of(DayOfWeek.tue, 300), of(DayOfWeek.wed, 300)],
          ),
          [(DayOfWeek.wed, 300.0)],
        );
      });
    }
  });

  test('the same new row has one id however often the sync is computed', () {
    withClock(Clock.fixed(_now), () {
      final sent = SentWeeks.of([_mondays[_w53]!, _mondays[_w01]!], const [])!;
      final merge = MenuShoppingMergePlanner.preview(
        TwoWeekSource.join([
          for (final week in sent.weeks) _source(week, both[week]!),
        ], sent),
        const MenuShoppingPantry.read([]),
        const MenuShoppingMergeOptions(),
      );
      final sync = WeekListSync(merge, listWeek: _w53);
      expect(
        [for (final row in sync.writeFor(const []).add) row.id],
        [for (final row in sync.writeFor(const []).add) row.id],
      );
    });
  });
}

Map<String, List<_Dish>> _only(Map<String, List<_Dish>> menu, String week) => {
  week: menu[week]!,
};
