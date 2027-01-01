/// BUT-2545: fresh food that does not keep for every dish of the week becomes
/// one row for each purchase. The table runs the whole way: the week, the
/// pantry, the split and the sync into the list.
library;

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/fresh_row_split.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/user_service.dart';

import '../../../test_support/fake_field_value_platform.dart';
import '../../../test_support/pantry_age_rows.dart';
import '../menu/entry_choice_fixtures.dart';

typedef _Dish = ({
  Recipe recipe,
  double factor,
  DayOfWeek? day,
  List<EntryVariant> choices,
});

/// One dish of one ingredient on [day].
_Dish _dish(
  DayOfWeek? day,
  double? amount, {
  String unit = 'g',
  String name = 'kycklingfilé',
  String? id,
}) {
  final raw = amount == null ? name : '${amount.toInt()} $unit $name';
  return (
    recipe: Recipe(
      core: RecipeCore(
        id: id ?? '$name-${day?.name}-$amount',
        title: 'Rätt',
        description: '',
        ingredients: [raw],
        structuredIngredients: [
          RecipeIngredient(amount: amount, unit: unit, name: name, raw: raw),
        ],
        instructions: const ['x'],
        mealType: 'Middag',
      ),
      type: RecipeType.personal,
    ),
    factor: 1,
    day: day,
    choices: const [],
  );
}

MenuShoppingMergePreview _preview(
  List<_Dish> dishes, {
  List<PantryItem> pantry = const [],
  List<UnifiedShoppingItem> onList = const [],
  MenuShoppingMergeOptions options = const MenuShoppingMergeOptions(),
  bool splitFresh = true,
  Set<String> ranOut = const {},
}) => withClock(
  Clock.fixed(kPantryNow),
  () => MenuShoppingMergePlanner.preview(
    MenuShoppingSource(
      week: kPantryNow,
      placements: [
        for (final d in dishes) (recipe: d.recipe, factor: d.factor),
      ],
      slots: [
        for (final d in dishes) (day: d.day, meal: ShoppingOriginMeal.middag),
      ],
      choices: [for (final d in dishes) d.choices],
      recipeCount: dishes.length,
      boughtParts: WeekListReconciler.boughtParts(
        _list(onList),
        ShoppingRowOrigin.plan,
      ),
      openParts: WeekListReconciler.openParts(
        _list(onList),
        ShoppingRowOrigin.plan,
      ),
    ),
    MenuShoppingPantry.read(pantry),
    options,
    splitFresh: splitFresh,
    ranOut: ranOut,
  ),
);

UnifiedShoppingList _list(List<UnifiedShoppingItem> items) =>
    UnifiedShoppingList(
      id: 'l',
      name: 'v. 51',
      ownerId: 'u',
      ownerDisplayName: '',
      items: items,
      type: ListType.personal,
      menuItemIds: [for (final item in items) item.id],
    );

/// (part, amount, unit) of each line to buy.
List<(int, double?, String)> _lines(MenuShoppingMergePreview merge) => [
  for (final line in merge.lines) (line.part, line.amount, line.unit),
];

/// What is left to buy for an unsaved dish, by its title, when the 600 g row
/// of the unsaved dish [bought] is ticked on another week list.
List<(int, double?, String)> Function(String title) _afterBuying(
  String bought,
) {
  final mondays = [kPantryNow, kPantryNow.add(const Duration(days: 7))];
  final sent = SentWeeks.of(mondays, const [], now: kPantryNow)!;

  // A linked recipe that is not saved: its rows carry no recipe id.
  MenuShoppingSource source(String title) => MenuShoppingSource(
    week: kPantryNow,
    placements: [
      (
        recipe: _dish(DayOfWeek.tue, 600).recipe.copyWith(
          title: title,
          createdBy: RecipeOrigin.linkCreator,
        ),
        factor: 1,
      ),
    ],
    slots: const [(day: DayOfWeek.tue, meal: ShoppingOriginMeal.middag)],
    choices: const [[]],
    weeks: [sent.weeks.first],
    sent: sent,
    recipeCount: 1,
  );

  MenuShoppingMergePreview preview(MenuShoppingSource source) => withClock(
    Clock.fixed(kPantryNow),
    () => MenuShoppingMergePlanner.preview(
      source,
      const MenuShoppingPantry.read([]),
      const MenuShoppingMergeOptions(mergeDuplicates: false),
      splitFresh: true,
    ),
  );

  final row = WeekListReconciler.stamp([
    preview(source(bought)).lines.single.toWeekItem(),
  ], ShoppingRowOrigin.plan).single.copyWith(bought: true);
  expect(row.origins!.entries.single.recipeId, isEmpty);

  return (title) => _lines(
    preview(
      source(title).withRowsOnList(
        const [],
        listWeek: IsoWeekUtils.weekKeyOf(kPantryNow),
        otherRows: [row],
      ),
    ),
  );
}

PersonalMergeWrite _sync(
  List<UnifiedShoppingItem> onList,
  List<_Dish> dishes, {
  List<PantryItem> pantry = const [],
  MenuShoppingMergeOptions options = const MenuShoppingMergeOptions(),
}) {
  final merge = _preview(
    dishes,
    pantry: pantry,
    onList: onList,
    options: options,
  );
  return WeekListReconciler.reconcile(
    listRows: onList,
    fresh: WeekListReconciler.stamp([
      for (final line in merge.lines) line.toWeekItem(),
    ], ShoppingRowOrigin.plan),
    origin: ShoppingRowOrigin.plan,
    neededParts: merge.neededParts,
  );
}

/// [onList] after [write].
List<UnifiedShoppingItem> _after(
  List<UnifiedShoppingItem> onList,
  PersonalMergeWrite write,
) {
  final gone = {for (final row in write.remove) row.id};
  final updated = {for (final row in write.update) row.id: row};
  return [
    for (final row in onList)
      if (!gone.contains(row.id)) updated[row.id] ?? row,
    ...write.add,
  ];
}

UnifiedShoppingItem _row(
  int part,
  double amount, {
  String unit = 'g',
  bool bought = false,
  DayOfWeek? day,
  String name = 'kycklingfilé',
  DateTime? tickedAt,
}) => withClock(
  // Ticked just before the pantry row of the purchase was stamped.
  Clock.fixed(tickedAt ?? kPantryNow.subtract(const Duration(minutes: 1))),
  () => WeekListReconciler.stamp([
    UnifiedShoppingItem(
      id: 'part$part',
      name: name,
      amount: amount,
      unit: unit,
      category: ShoppingCategory.meat,
      origins: ShoppingItemOrigins.of([
        ShoppingItemOrigin(
          recipeId: '$name-${day?.name}-$amount',
          recipeName: 'Rätt',
          day: day,
          meal: ShoppingOriginMeal.middag,
          amount: amount,
          unit: unit,
        ),
      ]).withPart(part),
    ).copyWith(bought: bought),
  ], ShoppingRowOrigin.plan).single,
);

/// (id, or "new" for an added row, part, amount in g, bought) of every row.
List<(String, int, double, bool)> _show(List<UnifiedShoppingItem> rows) => [
  for (final row in rows)
    (
      row.id.startsWith('part') ? row.id : 'new',
      row.origins?.part ?? 1,
      row.unit == 'kg' ? row.amount * 1000 : row.amount,
      row.bought,
    ),
];

PantryItem _atHome(double? grams) =>
    agedRow('kycklingfilé', quantity: grams, unit: 'g');

/// "Har hemma" on the row of [part], through the real check-off service with
/// "Lägg köpta varor i skafferiet" off: the list without the row, and the
/// pantry as the answer left it.
Future<({List<UnifiedShoppingItem> list, List<PantryItem> pantry})> _haveAtHome(
  List<UnifiedShoppingItem> list, {
  required int part,
  List<PantryItem> pantry = const [],
}) => withClock(Clock.fixed(kPantryNow), () async {
  var stored = pantry;
  final pantryService = _Pantry();
  when(() => pantryService.watchAllWithSource(any())).thenAnswer(
    (_) => Stream.value((items: stored, fromCache: false)),
  );
  when(() => pantryService.writeRows(any(), any())).thenAnswer((inv) async {
    final rows = inv.positionalArguments[1] as List<PantryRowChange>;
    final after = {for (final row in rows) row.itemId: row.after!};
    stored = [for (final item in stored) after[item.id] ?? item];
  });
  when(
    () => pantryService.addFromShoppingItem(
      any(),
      any(),
      withAmount: any(named: 'withAmount'),
    ),
  ).thenAnswer((inv) async {
    final item = inv.positionalArguments[1] as UnifiedShoppingItem;
    final known = inv.namedArguments[#withAmount] == true && item.amount > 0;
    final added = agedRow(
      item.name,
      id: 'p${stored.length}',
      quantity: known ? item.amount : null,
      unit: known ? item.unit : 'st',
    );
    stored = [...stored, added];
    return added;
  });
  when(() => pantryService.receiptFor(any(), any())).thenAnswer(
    (inv) async => PantryCheckoffReceipt(
      inv.positionalArguments[1] as List<PantryRowChange>,
    ),
  );
  final service = ShoppingCheckoffPantryService(
    pantryService: pantryService,
    userService: _Users(),
  );
  final row = list.singleWhere((row) => (row.origins?.part ?? 1) == part);
  await service.haveAtHome('u', row, rows: list);
  await service.dispose();
  return (list: [...list]..remove(row), pantry: stored);
});

class _Pantry extends Mock implements PantryService {}

class _Users extends Mock implements UserService {}

void main() {
  setUpAll(() {
    installFakeFieldValuePlatform();
    registerFallbackValue(UnifiedShoppingItem(name: 'x', amount: 1));
  });

  final tue = _dish(DayOfWeek.tue, 600);
  final sun = _dish(DayOfWeek.sun, 800);
  // Another dish of the week that changes, so the week is sent again.
  final soup = _dish(DayOfWeek.mon, 2, unit: 'dl', name: 'ris');

  group('the fixed windows', () {
    const windows = {
      1: [1, 2, 2, 3, 3, 4, 4],
      3: [1, 1, 1, 2, 2, 2, 2],
      4: [1, 1, 1, 1, 2, 2, 2],
      5: [1, 1, 1, 1, 1, 2, 2],
      7: [1, 1, 1, 1, 1, 1, 1],
    };
    for (final MapEntry(key: days, value: parts) in windows.entries) {
      test('food that keeps $days days', () {
        expect([
          for (final day in DayOfWeek.values) FreshRowSplit.partOf(day, days),
        ], parts);
      });
    }

    test('no part spans more days than the food keeps and one more', () {
      for (final MapEntry(key: days, value: parts) in windows.entries) {
        for (final part in parts.toSet()) {
          expect(
            parts.where((p) => p == part).length,
            lessThanOrEqualTo(days + 1),
          );
        }
      }
    });

    test('a dish without a day is in the first part', () {
      expect(FreshRowSplit.partOf(null, 3), 1);
    });
  });

  group('earliestFirst', () {
    UnifiedShoppingItem row(String id, String? week, int part, {String? to}) =>
        UnifiedShoppingItem(
          id: id,
          name: 'kycklingfilé',
          amount: 1,
          origins: ShoppingItemOrigins.of(
            const [],
          ).withPart(part).withWeeks(week: week, lastWeek: to),
        );
    List<String> order(List<UnifiedShoppingItem> rows, {String? listWeek}) => [
      for (final r in FreshRowSplit.earliestFirst(rows, listWeek: listWeek))
        r.id,
    ];

    test('the purchases of one food stand in order over the weeks too', () {
      expect(
        order([
          row('d', '2027-W01', 2),
          row('b', '2026-W53', 2),
          UnifiedShoppingItem(id: 'smör', name: 'smör', amount: 1),
          row('c', '2027-W01', 1),
          row('a', '2026-W53', 1),
        ]),
        ['a', 'b', 'smör', 'c', 'd'],
      );
    });

    test('a row that names no week counts by the list\'s', () {
      final rows = [row('b', '2027-W01', 1), row('a', null, 2)];
      expect(order(rows, listWeek: '2026-W53'), ['a', 'b']);
      expect(order(rows, listWeek: '2027-W02'), ['b', 'a']);
    });

    test('a row whose week nobody knows keeps its place', () {
      expect(
        order([
          row('typed', null, 1),
          row('b', '2027-W01', 1),
          row('a', '2026-W53', 1),
        ]),
        ['typed', 'a', 'b'],
      );
    });
  });

  group('the rows', () {
    test('chicken on Tuesday and Sunday is two rows, each with its dish', () {
      final merge = _preview([tue, sun]);

      expect(_lines(merge), [(1, 600, 'g'), (2, 800, 'g')]);
      expect(
        [for (final line in merge.lines) line.origins.single.day],
        [DayOfWeek.tue, DayOfWeek.sun],
      );
      expect(merge.lines.last.toWeekItem().origins!.part, 2);
      expect(merge.neededParts.values.single, {1, 2});
    });

    test('dishes in one window share a row, and a late dish alone is '
        'already part 2', () {
      expect(_lines(_preview([tue, _dish(DayOfWeek.wed, 600)])), [
        (1, 1.2, 'kg'),
      ]);
      expect(_lines(_preview([sun])), [(2, 800, 'g')]);
    });

    test('food that keeps is one row, as before', () {
      final merge = _preview([
        _dish(DayOfWeek.mon, 2, unit: 'dl', name: 'ris'),
        _dish(DayOfWeek.sun, 3, unit: 'dl', name: 'ris'),
      ]);
      expect(_lines(merge), [(1, 5, 'dl')]);
      expect(merge.neededParts, isEmpty);
    });

    test('rows going to another list are not split', () {
      final merge = _preview([tue, sun], splitFresh: false);
      expect(_lines(merge), [(1, 1.4, 'kg')]);
      expect(merge.neededParts, isEmpty);
    });

    test('the sheet\'s figures add up', () {
      for (final pantry in [
        <PantryItem>[],
        [_atHome(600)],
        [_atHome(1400)],
      ]) {
        final merge = _preview([tue, sun, soup], pantry: pantry);
        expect(
          merge.rawRowCount - merge.mergedCount,
          merge.lines.length + merge.covered.length,
          reason: '${pantry.firstOrNull?.quantity}',
        );
      }
    });

    test('more dishes than a row keeps are all counted', () {
      final merge = _preview([
        for (var i = 0; i < 10; i++) _dish(DayOfWeek.tue, 10, id: 'early$i'),
        for (var i = 0; i < 10; i++) _dish(DayOfWeek.sun, 20, id: 'late$i'),
      ]);
      expect(_lines(merge), [(1, 100, 'g'), (2, 200, 'g')]);
      expect(merge.lines.last.toWeekItem().origins!.more, 2);
    });

    test('each part reads in its own unit', () {
      final merge = _preview([
        _dish(DayOfWeek.mon, 2, unit: 'msk', name: 'persilja'),
        _dish(DayOfWeek.sun, 1, unit: 'dl', name: 'persilja'),
      ]);
      expect(_lines(merge), [(1, 2, 'msk'), (2, 1, 'dl')]);
    });

    test('a dish without an amount keeps its row, and one without a day is '
        'bought first', () {
      expect(_lines(_preview([tue, _dish(DayOfWeek.sun, null)])), [
        (1, 600, 'g'),
        (2, null, ''),
      ]);
      expect(_lines(_preview([_dish(null, 300), sun])), [
        (1, 300, 'g'),
        (2, 800, 'g'),
      ]);
    });

    test('with "Slå samman dubbletter" off every line stays and carries its '
        'part', () {
      final merge = _preview([
        tue,
        _dish(DayOfWeek.wed, 200),
        sun,
      ], options: const MenuShoppingMergeOptions(mergeDuplicates: false));
      expect(
        [for (final (part, amount, _) in _lines(merge)) (part, amount)],
        unorderedEquals([(1, 600), (1, 200), (2, 800)]),
      );
      expect(merge.mergedCount, 0);
    });

    test('a swap for one portion keeps its share on both days', () {
      const line = '400 g kycklingfilé eller torsk';
      final base = butterOrMargarine(id: 'gryta', ingredients: [line]);
      final recipe = base.copyWith(
        tagResult: base.tagResult!.copyWith(
          lineChoices: LineChoices(
            lines: [
              ChoosableLine(
                index: 0,
                hash: LineChoices.hashOf(line),
                alternatives: const [
                  LineAlternative(
                    name: 'kycklingfilé',
                    allergens: {},
                    diets: {},
                    known: true,
                  ),
                  LineAlternative(
                    name: 'torsk',
                    allergens: {'fisk'},
                    diets: {},
                    known: true,
                  ),
                ],
              ),
            ],
            freeAllergens: const {},
            freeDiets: const {},
          ),
        ),
      );
      final cod = EntryVariant(
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(line),
        chosen: 'torsk',
      );
      // The dish cooked once for three and once, swapped, for one.
      final merge = _preview([
        for (final day in [DayOfWeek.tue, DayOfWeek.sun]) ...[
          (recipe: recipe, factor: 0.75, day: day, choices: const []),
          (recipe: recipe, factor: 0.25, day: day, choices: [cod]),
        ],
      ]);
      final byName = <String, List<(int, double?)>>{};
      for (final row in merge.lines) {
        (byName[row.name] ??= []).add((row.part, row.amount));
      }
      expect(byName['kycklingfilé'], [(1, 300), (2, 300)]);
      expect(byName['torsk'], [(1, 100), (2, 100)]);
      expect(
        merge.lines
            .where((row) => row.name == 'torsk')
            .last
            .origins
            .single
            .insteadOf,
        'kycklingfilé',
      );
    });
  });

  group('the pantry is counted once over the parts', () {
    test('it goes to the earliest part first', () {
      expect(_lines(_preview([tue, sun], pantry: [_atHome(300)])), [
        (1, 300, 'g'),
        (2, 800, 'g'),
      ]);
      final second = _preview([tue, sun], pantry: [_atHome(700)]).lines.single;
      expect((second.part, second.unit), (2, 'g'));
      expect(second.amount, closeTo(700, 1e-6));
      expect(_lines(_preview([tue, sun], pantry: [_atHome(1400)])), isEmpty);
    });

    test('the unit at home and of the whole row do not matter', () {
      final merge = _preview(
        [tue, sun],
        pantry: [agedRow('kycklingfilé', quantity: 0.7, unit: 'kg')],
      );
      expect(merge.lines.single.amount, closeTo(700, 1e-6));
      expect(merge.lines.single.unit, 'g');
    });

    test('pieces are rounded up in each part', () {
      final merge = _preview([
        _dish(DayOfWeek.tue, 1.5, unit: 'st'),
        _dish(DayOfWeek.sun, 1.5, unit: 'st'),
      ]);
      expect(_lines(merge), [(1, 2, 'st'), (2, 2, 'st')]);
    });

    test('food without an amount covers every part, but is the purchase once '
        'a part is ticked', () {
      expect(_lines(_preview([tue, sun], pantry: [_atHome(null)])), isEmpty);

      final merge = _preview(
        [tue, sun],
        pantry: [_atHome(null)],
        onList: [_row(1, 600, bought: true, day: DayOfWeek.tue)],
      );
      expect(_lines(merge), contains((2, 800, 'g')));
      expect(merge.covered, isEmpty);
      expect(merge.coveredBy, isEmpty);
    });

    group('a ticked part whose purchase is not in the pantry', () {
      final ticked = _row(2, 800, bought: true, day: DayOfWeek.sun);
      PantryItem before(double? grams) =>
          agedRow('kycklingfilé', quantity: grams, unit: 'g', daysAgo: 1);

      test('takes nothing from what is at home', () {
        final merge = _preview(
          [tue, sun],
          pantry: [before(600)],
          onList: [ticked],
        );
        expect([for (final line in merge.lines) line.part], [2]);
        expect(
          _sync([ticked], [tue, sun], pantry: [before(600)]).isEmpty,
          isTrue,
        );
      });

      test('does not turn food without an amount into its purchase', () {
        expect(
          _lines(
            _preview([tue, sun], pantry: [before(null)], onList: [ticked]),
          ),
          isEmpty,
        );
      });

      test('a pantry row without a date is no sign of it, and a tick without '
          'a time is read as arrived', () {
        final undated = agedRow(
          'kycklingfilé',
          quantity: 600,
          unit: 'g',
          daysAgo: null,
          expiry: DateTime(2027),
        );
        expect(
          _sync([ticked], [tue, sun], pantry: [undated]).isEmpty,
          isTrue,
        );

        final timeless = UnifiedShoppingItem.fromJson(
          ticked.toJson()..['purchasedAt'] = null,
        );
        final write = _sync([timeless], [tue, sun], pantry: [before(600)]);
        expect(write.add.single.amount, 600);
      });
    });

    test('unsure food and "Slut" leave every part in full', () {
      final old = agedRow(
        'kycklingfilé',
        quantity: 2000,
        unit: 'g',
        daysAgo: 7,
      );
      final unsure = _preview([tue, sun], pantry: [old]);
      expect(_lines(unsure), [(1, 600, 'g'), (2, 800, 'g')]);
      expect(unsure.lines.every((line) => line.uncertain), isTrue);

      final gone = _preview(
        [tue, sun],
        pantry: [_atHome(5000)],
        ranOut: {'kycklingfilé'},
      );
      expect(_lines(gone), [(1, 600, 'g'), (2, 800, 'g')]);
      expect(gone.usedUp, hasLength(1));
    });
  });

  group(
    'with "Slå samman dubbletter" off, a ticked row for an unsaved dish',
    () {
      test('does not answer for another', () {
        final toBuy = _afterBuying('Soppa');

        expect(toBuy('Soppa'), isEmpty);
        expect(toBuy('Gryta'), [(1, 600, 'g')]);
      });

      test('answers for its own when the stored name was trimmed and cut', () {
        for (final title in [
          '  ${'Grönsakssoppa-' * 8}  ',
          // The cut at 80 lands just after a space.
          '${'a' * 79} soppa',
        ]) {
          expect(_afterBuying(title)(title), isEmpty, reason: title);
        }
      });
    },
  );

  group('the list when the week changes', () {
    const noPantry = MenuShoppingMergeOptions(subtractPantry: false);
    final open1 = _row(1, 600, day: DayOfWeek.tue);
    final open2 = _row(2, 800, day: DayOfWeek.sun);
    final bought1 = _row(1, 600, bought: true, day: DayOfWeek.tue);
    final bought2 = _row(2, 800, bought: true, day: DayOfWeek.sun);
    final sunToTue = _dish(DayOfWeek.tue, 800);

    final cases =
        <
          ({
            String name,
            List<UnifiedShoppingItem> onList,
            List<_Dish> week,
            List<PantryItem> pantry,
            MenuShoppingMergeOptions options,
            List<(String, int, double, bool)> then,
          })
        >[
          (
            name: 'an empty list',
            onList: [],
            week: [tue, sun],
            pantry: [],
            options: const MenuShoppingMergeOptions(),
            then: [('new', 1, 600, false), ('new', 2, 800, false)],
          ),
          (
            name: '1 ticked and at home, 2 open',
            onList: [bought1, open2],
            week: [tue, sun],
            pantry: [_atHome(600)],
            options: const MenuShoppingMergeOptions(),
            then: [('part1', 1, 600, true), ('part2', 2, 800, false)],
          ),
          (
            name: '1 open, 2 ticked and at home',
            onList: [open1, bought2],
            week: [tue, sun],
            pantry: [_atHome(800)],
            options: const MenuShoppingMergeOptions(),
            then: [('part1', 1, 600, false), ('part2', 2, 800, true)],
          ),
          (
            name: '2 ticked and at home, chicken comes on Tuesday',
            onList: [bought2],
            week: [tue, sun],
            pantry: [_atHome(800)],
            options: const MenuShoppingMergeOptions(),
            then: [('part2', 2, 800, true), ('new', 1, 600, false)],
          ),
          (
            name: '2 ticked, its dish moves to Tuesday',
            onList: [bought2],
            week: [sunToTue],
            pantry: [_atHome(800)],
            options: const MenuShoppingMergeOptions(),
            then: [('part2', 2, 800, true)],
          ),
          (
            name: '2 ticked, its dish moves to Tuesday, pantry switch off',
            onList: [bought2],
            week: [sunToTue],
            pantry: [],
            options: noPantry,
            then: [('part2', 2, 800, true)],
          ),
          (
            name: '2 open, its dish moves to Tuesday',
            onList: [open2],
            week: [sunToTue],
            pantry: [],
            options: const MenuShoppingMergeOptions(),
            then: [('part2', 1, 800, false)],
          ),
          (
            name: 'both open, the Tuesday dish is taken off',
            onList: [open1, open2],
            week: [sun],
            pantry: [],
            options: const MenuShoppingMergeOptions(),
            then: [('part2', 2, 800, false)],
          ),
          (
            name: 'an open row from before parts, in kg',
            onList: [_row(1, 1.4, unit: 'kg')],
            week: [tue, sun],
            pantry: [],
            options: const MenuShoppingMergeOptions(),
            then: [('part1', 1, 600, false), ('new', 2, 800, false)],
          ),
          (
            name: '1.2 kg ticked, one dish moves to Sunday, pantry switch off',
            onList: [_row(1, 1.2, unit: 'kg', bought: true)],
            week: [tue, _dish(DayOfWeek.sun, 600)],
            pantry: [],
            options: noPantry,
            then: [('part1', 1, 1200, true), ('new', 2, 600, false)],
          ),
        ];
    for (final c in cases) {
      test(c.name, () {
        final next = _after(
          c.onList,
          _sync(c.onList, c.week, pantry: c.pantry, options: c.options),
        );
        expect(_show(next), c.then);

        expect(
          _sync(next, c.week, pantry: c.pantry, options: c.options).isEmpty,
          isTrue,
          reason: 'sending the same week again writes nothing',
        );
      });
    }
  });

  group('the follow after "Har hemma" on one part', () {
    test('writes only its amount, and an earlier open part takes it first: '
        'the amount left to buy is right', () async {
      final list = [
        _row(1, 600, day: DayOfWeek.tue),
        _row(2, 800, day: DayOfWeek.sun),
      ];
      final answered = await _haveAtHome(list, part: 2);

      expect(answered.pantry.single.quantity, 800);
      final next = _after(
        answered.list,
        _sync(answered.list, [tue, sun], pantry: answered.pantry),
      );
      expect(_show(next), [('new', 2, 600, false)]);
    });

    test('a ticked part that never reached the pantry does not bring the '
        'answered one back', () async {
      for (final ticked in [
        _row(1, 600, bought: true, day: DayOfWeek.tue),
        _row(1, 0.6, unit: 'kg', bought: true, day: DayOfWeek.tue),
      ]) {
        final answered = await _haveAtHome([
          ticked,
          _row(2, 800, day: DayOfWeek.sun),
        ], part: 2);

        expect(answered.pantry.single.quantity, closeTo(1400, 1e-6));
        expect(
          _sync(answered.list, [tue, sun], pantry: answered.pantry).isEmpty,
          isTrue,
          reason: ticked.unit,
        );
      }
    });

    test('nor when the two are in units that do not convert', () async {
      final week = [
        _dish(DayOfWeek.mon, 2, unit: 'msk', name: 'persilja'),
        _dish(DayOfWeek.sun, 1, unit: 'kruka', name: 'persilja'),
      ];
      final [monday, sunday] = _sync(const [], week).add;
      final ticked = withClock(
        Clock.fixed(kPantryNow.subtract(const Duration(minutes: 1))),
        () => monday.copyWith(bought: true),
      );
      final answered = await _haveAtHome([ticked, sunday], part: 2);

      expect(answered.pantry.single.quantity, 1);
      expect(
        _sync(answered.list, week, pantry: answered.pantry).isEmpty,
        isTrue,
      );
    });

    final uncountable = <String, List<_Dish>>{
      'two units in one part': [
        _dish(DayOfWeek.mon, 2, unit: 'msk', name: 'persilja'),
        _dish(DayOfWeek.mon, 1, unit: 'kruka', name: 'persilja'),
        _dish(DayOfWeek.sun, 1, unit: 'kruka', name: 'persilja'),
      ],
      'a unit each': [
        _dish(DayOfWeek.mon, 2, unit: 'msk', name: 'persilja'),
        _dish(DayOfWeek.sun, 1, unit: 'kruka', name: 'persilja'),
      ],
      'one part without an amount': [tue, _dish(DayOfWeek.sun, null)],
      'no amounts': [
        _dish(DayOfWeek.tue, null),
        _dish(DayOfWeek.sun, null),
      ],
    };
    for (final MapEntry(key: name, value: week) in uncountable.entries) {
      for (final part in [1, 2]) {
        test('$name, answered on part $part: the other one stays to buy until '
            'it is answered too', () async {
          final list = _sync(const [], week).add;
          expect([for (final row in list) row.origins!.part], [1, 2]);

          final once = await _haveAtHome(list, part: part);
          expect(
            _sync(once.list, week, pantry: once.pantry).isEmpty,
            isTrue,
            reason: 'the other row is neither taken off nor joined by one',
          );

          final twice = await _haveAtHome(
            once.list,
            part: 3 - part,
            pantry: once.pantry,
          );
          expect(twice.list, isEmpty);
          expect(
            _sync(twice.list, week, pantry: twice.pantry).isEmpty,
            isTrue,
          );
        });
      }
    }

    test('food without an amount put in the pantry with both rows open still '
        'covers both', () {
      final write = _sync(
        [
          _row(1, 600, day: DayOfWeek.tue),
          _row(2, 800, day: DayOfWeek.sun),
        ],
        [tue, sun],
        pantry: [_atHome(null)],
      );
      expect([for (final row in write.remove) row.id], ['part1', 'part2']);
      expect(write.add, isEmpty);
    });
  });
}
