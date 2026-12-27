/// Plan rule 25 (BUT-2488): the list buys the recipe's food for the others and
/// the swap for the one who gets it, says nothing of whose it is, and the
/// pantry gives up what was cooked.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/cooked_pantry_plan.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_source_reader.dart';
import 'package:butlery/services/shopping/menu_week_placements.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/viewmodels/cooking/portion_lines.dart';
import 'package:butlery/viewmodels/hem/hem_dish_read.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _Weeks extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

const _chicken = '600 g kycklingfilé';
const _halloumi = '480 g halloumi';

EntryVariant _portion({String need = 'vegetarisk', String to = _halloumi}) =>
    EntryVariant(
      kind: EntryVariantKind.portionSwap,
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(_chicken),
      chosen: to,
      reasonKey: need,
    );

PortionShare _share(
  int portions,
  int total, {
  List<String> names = const ['Elsa'],
  int group = 0,
}) => (
  group: group,
  self: false,
  names: names,
  unnamed: 0,
  nth: 1,
  portions: portions,
  total: total,
);

final Recipe _dish = RecipeFactory.build(
  id: 'd1',
  title: 'Kyckling med ris',
  portions: 4,
  ingredients: const [_chicken, '4 dl ris'],
);

final _home = PortionHousehold(
  on: true,
  eaters: const [
    PortionEater(
      memberId: 'elsa',
      allergens: {},
      diets: {'vegetarisk'},
      name: 'Elsa',
    ),
  ],
  people: {
    for (final id in ['malin', 'erik', 'liv', 'elsa'])
      id: UserAllergenPreferences.none,
  },
);

WeeklyMenuPlan _week({List<String>? middag}) => WeeklyMenuPlan(
  id: 'w',
  userId: 'malin',
  weekStartDate: DateTime(2026, 12, 21),
  entries: [
    WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: _dish.id,
      recipeTitle: _dish.title,
      variants: [_portion()],
    ),
  ],
  presenceBySlot: {
    if (middag != null) DayOfWeek.mon: {MealSlot.middag: middag},
  },
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

PantryItem _stock(String name, double grams) => PantryItem(
  id: name,
  ingredientId: name,
  ingredientName: name,
  quantity: grams,
  unit: 'g',
  location: PantryLocation.fridge,
  addedAt: DateTime(2026, 12, 20),
  updatedAt: DateTime(2026, 12, 20),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(DateTime(2026)));

  Map<String, double?> bought(WeeklyMenuPlan week, [PortionHousehold? home]) {
    final placed = MenuWeekPlacements.of(
      week,
      {_dish.id: _dish},
      LunchboxShoppingPortions.empty,
      household: home ?? _home,
    );
    final rows = MenuShoppingAggregator.aggregateForMerge(
      placed.placements,
      slots: placed.slots,
      choices: placed.choices,
    ).items;
    expect(
      rows.expand((r) => r.origins).map((o) => o.insteadOf),
      everyElement(isNull),
    );
    expect(
      jsonEncode([
        for (final r in rows)
          for (final o in r.origins) '${o.recipeName} ${o.amount}',
      ]),
      isNot(contains('Elsa')),
    );
    return {for (final r in rows) r.name.toLowerCase(): r.amount};
  }

  /// Rows 0 and 1 swapped for whoever avoids the need given with each.
  List<EntryVariant> shownFor(
    List<(int, String)> rows,
    List<Set<String>> avoided,
  ) {
    final week = _week();
    final entry = week.entries.single.copyWith(
      variants: [
        for (final (index, need) in rows)
          EntryVariant(
            ingredientIndex: index,
            lineHash: LineChoices.hashOf(_dish.core.ingredients[index]),
            chosen: index == 0 ? '480 g halloumi' : '4 dl bulgur',
            kind: EntryVariantKind.portionSwap,
            reasonKey: need,
          ),
      ],
    );
    return PortionHousehold(
      on: true,
      eaters: [
        for (final (i, keys) in avoided.indexed)
          PortionEater(memberId: 'p$i', allergens: keys, diets: const {}),
      ],
      people: {
        for (final id in ['malin', 'erik', 'liv', 'p0', 'p1'])
          id: UserAllergenPreferences.none,
      },
    ).portionsAt(week, entry, _dish).shown;
  }

  void splits(List<EntryVariant> shown, {required int others, int each = 1}) {
    List<String> at(int portions) => [
      for (final line in PortionLines.of(_dish, shown, portions: portions)[0]!)
        line.text,
    ];
    expect(at(4), [
      '${others * 150} g kycklingfilé',
      for (var i = 0; i < each; i++) '120 g halloumi',
    ]);
    expect(at(6).first, '${(others + 2) * 150} g kycklingfilé');
    final rows = MenuShoppingAggregator.aggregateForMerge(
      [(recipe: _dish, factor: 1)],
      choices: [shown],
    ).items;
    final amounts = {for (final r in rows) r.name.toLowerCase(): r.amount};
    expect(amounts['kycklingfilé'], others * 150);
    expect(amounts['halloumi'], each * 120);
  }

  test('two people nobody may name, with different needs, get a portion '
      'each', () {
    splits(
      shownFor(
        const [(0, 'mjölk'), (1, 'gluten')],
        const [
          {'mjölk'},
          {'mjölk', 'gluten'},
        ],
      ),
      others: 2,
      each: 2,
    );
  });

  test('one person with two needs on a row gets one portion', () {
    splits(
      shownFor(
        const [(0, 'mjölk'), (0, 'laktos')],
        const [
          {'mjölk', 'laktos'},
        ],
      ),
      others: 3,
    );
  });

  test('the others get what the recipe says and one gets the swap', () {
    expect(bought(_week()), {'kycklingfilé': 450, 'halloumi': 120, 'ris': 4});
  });

  test('two at the table: half of each', () {
    expect(bought(_week(middag: ['malin', 'elsa'])), {
      'kycklingfilé': 150,
      'halloumi': 120,
      'ris': 2,
    });
  });

  test('eating alone, nothing is bought of what they do not eat', () {
    expect(bought(_week(middag: ['elsa'])), {'halloumi': 120, 'ris': 1});
  });

  test('away, or with the setting off, the dish is bought as written', () {
    expect(bought(_week(middag: ['malin', 'erik'])), {
      'kycklingfilé': 300,
      'ris': 2,
    });
    expect(bought(_week(), PortionHousehold.off), {
      'kycklingfilé': 600,
      'ris': 4,
    });
  });

  test('two people with the same swap share a row', () {
    final both = [
      _portion().sharedBy(_share(1, 4)),
      _portion(need: 'fläsk').sharedBy(_share(1, 4, names: ['Erik'], group: 1)),
    ];
    final rows = MenuShoppingAggregator.aggregateForMerge(
      [(recipe: _dish, factor: 1)],
      choices: [both],
    ).items;
    expect(
      {for (final r in rows) r.name.toLowerCase(): r.amount},
      {'kycklingfilé': 300, 'halloumi': 240, 'ris': 4},
    );
  });

  test('the pantry gives up both foods, each its part', () {
    final takes = CookedPantryPlan.of(
      _dish,
      variants: [_portion().sharedBy(_share(1, 4))],
      portions: 4,
      pantry: [_stock('kycklingfilé', 1000), _stock('halloumi', 200)],
    );
    expect(
      {for (final t in takes) t.item.id: t.amount},
      {'kycklingfilé': 450, 'halloumi': 120},
    );
  });

  test('all is at home only when the swap is too', () {
    final variants = [_portion().sharedBy(_share(1, 4))];
    final most = [_stock('kycklingfilé', 600), _stock('ris', 4000)];
    final dish = _dish.copyWith(ingredients: const [_chicken]);
    expect(
      RecipePantryCheck.allAtHome(dish, most, variants: variants),
      isFalse,
    );
    expect(
      RecipePantryCheck.allAtHome(dish, [
        ...most,
        _stock('halloumi', 200),
      ], variants: variants),
      isTrue,
    );
  });

  test('Hem says all is at home only for what will be cooked', () async {
    final dish = _dish.copyWith(ingredients: const [_chicken]);
    Future<({List<EntryVariant> variants, bool allInPantry})> read(
      List<PantryItem> pantry,
      PortionHousehold? home,
    ) => HemDishRead(
      () async => pantry,
      (_) async => home,
    ).read(_week(), _week().entries.single, dish);

    final chicken = [_stock('kycklingfilé', 600)];
    final both = [...chicken, _stock('halloumi', 120)];
    expect((await read(chicken, _home)).allInPantry, isFalse);
    final shown = await read(both, _home);
    expect(shown.allInPantry, isTrue);
    expect(shown.variants.single.share!.names, ['Elsa']);

    final unread = await read(both, null);
    expect(unread.variants.single.share, isNull);
    expect(unread.allInPantry, isFalse);
  });

  test('a swap on a row rewritten since takes nothing from "all at home" in an '
      'unread household', () async {
    final dish = _dish.copyWith(ingredients: const ['500 g kycklingfilé']);
    final read = await HemDishRead(
      () async => [_stock('kycklingfilé', 600)],
      (_) async => null,
    ).read(_week(), _week().entries.single, dish);
    expect(read.allInPantry, isTrue);
  });

  test('cooked in an unread household, one portion is taken as the swap', () {
    Map<String, double> taken(Recipe dish) => {
      for (final t in CookedPantryPlan.of(
        dish,
        variants: [_portion()],
        portions: 4,
        pantry: [_stock('kycklingfilé', 2000), _stock('halloumi', 500)],
      ))
        t.item.id: t.amount,
    };
    expect(taken(_dish), {'kycklingfilé': 450, 'halloumi': 120});
    expect(
      taken(_dish.copyWith(ingredients: const ['800 g kycklingfilé'])),
      {'kycklingfilé': 800},
      reason: 'the row was rewritten, so the swap has lapsed',
    );
  });

  group('people nobody may name', () {
    const milk = {'mjölk'};
    const both = {'mjölk', 'gluten'};

    test('are counted by their rows, whoever is read first', () {
      for (final order in [
        [milk, both],
        [both, milk],
      ]) {
        final shown = shownFor(const [(0, 'mjölk'), (1, 'gluten')], order);
        expect(
          {for (final v in shown) (v.chosen, v.share!.nth)},
          {
            ('480 g halloumi', 1),
            ('480 g halloumi', 2),
            ('4 dl bulgur', 2),
          },
        );
      }
    });

    test('keep their number when the dish is cooked for more', () {
      final shown = shownFor(
        const [(0, 'mjölk'), (1, 'gluten')],
        const [milk, both],
      );
      expect(
        [for (final v in SwappedRows.sharedAt(shown, 6)) v.share!.nth],
        [for (final v in shown) v.share!.nth],
      );
    });

    test('have a number that is never stored, and tells two rows apart', () {
      final shown = shownFor(
        const [(0, 'mjölk'), (1, 'gluten')],
        const [milk, both],
      );
      final cheese = shown.where((v) => v.ingredientIndex == 0).toList();
      expect(cheese.first, isNot(cheese.last));
      expect(cheese.first.toFirestore('e'), cheese.last.toFirestore('e'));
      expect(cheese.first.toFirestore('e').values, isNot(contains('p0')));
    });
  });

  group('the rows on the recipe page', () {
    List<(String, int, bool)> lines(int portions, {PortionShare? share}) => [
      for (final l in PortionLines.of(
        _dish,
        [_portion().sharedBy(share ?? _share(1, 4))],
        portions: portions,
      )[0]!)
        (l.text, l.portions, l.share != null),
    ];

    test('say how much each needs', () {
      expect(lines(4), [
        ('450 g kycklingfilé', 3, false),
        ('120 g halloumi', 1, true),
      ]);
    });

    test('cooked for more, one still eats one portion', () {
      expect(lines(6), [
        ('750 g kycklingfilé', 5, false),
        ('120 g halloumi', 1, true),
      ]);
    });

    test('for whoever eats alone all of it grows', () {
      expect(lines(4, share: _share(1, 1)), [('480 g halloumi', 4, true)]);
    });

    test('with too few portions the dish is only made smaller', () {
      final one = lines(1);
      expect(one.map((l) => l.$1), ['112 ½ g kycklingfilé', '30 g halloumi']);
    });

    test('a swap whose household was not read is still shown, for one', () {
      final parts = PortionLines.of(_dish, [_portion()], portions: 4)[0]!;
      expect(parts.map((l) => l.text), [
        '450 g kycklingfilé',
        '120 g halloumi',
      ]);
      expect(parts.last.share!.unnamed, 1);
    });

    test('are none when nobody has a portion of their own', () {
      expect(PortionLines.of(_dish, const [], portions: 4), isEmpty);
    });

    test('become rows of their own on the way to the list', () {
      final toBuy = PortionLines.toBuy(_dish, [
        _portion().sharedBy(_share(1, 4)),
      ], portions: 4);
      expect(toBuy.core.ingredients, [
        '450 g kycklingfilé',
        '120 g halloumi',
        '4 dl ris',
      ]);
    });
  });

  test('shares follow the portions, two people counted together', () {
    final two = [
      _portion().sharedBy(_share(1, 4)),
      _portion(
        need: 'fläsk',
      ).sharedBy(_share(2, 4, names: ['Erik', 'Liv'], group: 1)),
    ];
    expect(
      [for (final v in SwappedRows.sharedAt(two, 6)) v.share],
      [
        _share(1, 6),
        _share(2, 6, names: ['Erik', 'Liv'], group: 1),
      ].map((s) => predicate<PortionShare?>((g) => '$g' == '$s')).toList(),
    );
    // Three eat something else, so three portions leave nothing for the rest.
    expect(SwappedRows.sharedAt(two, 3).map((v) => v.share!.total), [4, 4]);
  });

  test('a batch cooked larger than planned still gives one person one '
      'portion', () {
    final takes = CookedPantryPlan.of(
      _dish,
      variants: [_portion().sharedBy(_share(1, 4))],
      portions: 8,
      pantry: [_stock('kycklingfilé', 2000), _stock('halloumi', 500)],
    );
    expect(
      {for (final t in takes) t.item.id: t.amount},
      {'kycklingfilé': 1050, 'halloumi': 120},
    );
  });

  group('the week read for the list', () {
    Future<Map<String, double?>> readWith(PortionHousehold? home) async {
      final weeks = _Weeks();
      when(() => weeks.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: _week(), readFailed: false),
      );
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(recipes: [_dish], isInitialized: true)
        ..setLibraryRecipes([_dish]);
      final source = await MenuShoppingSourceReader(
        MenuShoppingLinks(
          menuPlans: () => weeks,
          recipes: () => recipes,
          auth: () => throw UnimplementedError(),
          pantry: () => throw UnimplementedError(),
          shopping: () => throw UnimplementedError(),
          analytics: () => throw UnimplementedError(),
          portionHousehold: (_) async => home,
        ),
        logName: 'test',
      ).readWeek(DateTime(2026, 12, 21));
      final rows = MenuShoppingAggregator.aggregateForMerge(
        source.placements,
        slots: source.slots,
        choices: source.choices,
      ).items;
      return {for (final r in rows) r.name.toLowerCase(): r.amount};
    }

    test('buys the swap for the one who gets it', () async {
      expect((await readWith(_home))['halloumi'], 120);
    });

    test('is refused when the household could not be read', () async {
      await expectLater(readWith(null), throwsStateError);
    });
  });
}
