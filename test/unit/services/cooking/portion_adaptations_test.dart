/// A swap on one person's portion (BUT-2488 del 5), over the real table,
/// registry and tagger. What must never happen is a portion called safe that
/// is not, or a dish taken that somebody else at the table cannot eat.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../viewmodels/menu/dish_swap_fixtures.dart';

const _steps = [
  'Koka riset.',
  'Stek falukorven i en stekpanna.',
  'Servera med riset.',
];

PortionEater _eater(
  String id, {
  Set<String> allergens = const {},
  Set<String> diets = const {},
}) => PortionEater(memberId: id, allergens: allergens, diets: diets, name: id);

UserAllergenPreferences _avoids({
  Set<String> allergens = const {},
  Set<String> diets = const {},
}) => UserAllergenPreferences(
  trackedAllergens: allergens,
  trackedDietary: diets,
  includeUnknownInMenu: false,
);

final _elsa = _eater('elsa', diets: {'vegetarisk'});

/// Malin, who eats everything, and Elsa, who is vegetarian.
PortionHousehold _home({
  bool on = true,
  List<PortionEater>? eaters,
  Map<String, UserAllergenPreferences> more = const {},
}) => PortionHousehold(
  on: on,
  readAt: DateTime(2026, 12),
  eaters: eaters ?? [_elsa],
  people: {
    'malin': UserAllergenPreferences.none,
    for (final e in eaters ?? [_elsa])
      e.memberId: _avoids(allergens: e.allergens, diets: e.diets),
    ...more,
  },
);

WeeklyMenuPlan _week(
  Recipe recipe,
  List<EntryVariant> variants, {
  Map<DayOfWeek, List<String>> middag = const {},
}) => WeeklyMenuPlan(
  id: 'w',
  userId: 'malin',
  weekStartDate: DateTime(2026, 12, 21),
  entries: [
    WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
      variants: variants,
    ),
  ],
  presenceBySlot: {
    for (final MapEntry(:key, :value) in middag.entries)
      key: {MealSlot.middag: value},
  },
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

void main() {
  late SwapRig rig;

  setUp(() async => rig = await SwapRig.create());
  tearDown(() => rig.dispose());

  Future<Recipe> sausage({
    String title = 'Falukorv med ris',
    List<String> steps = _steps,
    List<String> more = const [],
    int portions = 4,
  }) async {
    final dish = await rig.dish('d1', ['600 g falukorv', '3 dl ris', ...more]);
    return dish.copyWith(
      title: title,
      instructions: steps,
      portions: portions,
    );
  }

  group('the swap the app may make on one portion', () {
    test('is for the need of the one who cannot eat the dish', () async {
      final swap = await rig.adaptations.automaticPortions(
        await sausage(),
        household: _home(),
      );
      expect(swap, isNotNull);
      expect(swap!.onPortion, isTrue);
      final row = swap.variants.single;
      expect(row.isPortionSwap, isTrue);
      expect(row.auto, isTrue);
      expect(row.ingredientIndex, 0);
      expect(row.reasonKey, 'vegetarisk');
      expect(row.personId, isNull);
      expect(row.chosen, contains('vegetarisk'));
    });

    test('is never made while the household keeps to one dish', () async {
      expect(
        await rig.adaptations.automaticPortions(
          await sausage(),
          household: _home(on: false),
        ),
        isNull,
      );
    });

    test('is not made when the food is cooked into the dish', () async {
      for (final dish in [
        await sausage(title: 'Korvgryta'),
        await sausage(
          steps: const [
            'Stek falukorven.',
            'Häll på grädden och låt allt koka ihop.',
          ],
        ),
        // The recipe never says what is done with it.
        await sausage(steps: const ['Laga maten.']),
      ]) {
        expect(
          await rig.adaptations.automaticPortions(dish, household: _home()),
          isNull,
          reason: '${dish.title} ${dish.instructions}',
        );
      }
    });

    test('is not made when somebody else cannot eat the dish', () async {
      expect(
        await rig.adaptations.automaticPortions(
          await sausage(more: ['1 dl jordnötter']),
          household: _home(
            more: {
              // Someone who has not shared, so no swap may be made for them.
              'erik': _avoids(allergens: {'jordnötter'}),
            },
          ),
        ),
        isNull,
      );
    });

    test('is not made for a need the household was not told', () async {
      final home = _home(
        more: {
          'elsa': _avoids(diets: {'vegetarisk'}, allergens: {'jordnötter'}),
        },
      );
      expect(
        await rig.adaptations.automaticPortions(
          await sausage(more: ['1 dl jordnötter']),
          household: home,
        ),
        isNull,
      );
    });

    test('is not made when a row cannot be read', () async {
      expect(
        await rig.adaptations.automaticPortions(
          await sausage(more: ['2 msk zhoug']),
          household: _home(
            eaters: [
              _eater('elsa', diets: {'vegetarisk'}, allergens: {'jordnötter'}),
            ],
          ),
        ),
        isNull,
      );
    });

    test('is not made when the wish rules out what the dish holds', () async {
      expect(
        await rig.adaptations.automaticPortions(
          await sausage(),
          household: _home(),
          dishWide: {'fläsk'},
        ),
        isNull,
      );
    });
  });

  group('at the meal', () {
    late Recipe dish;
    late List<EntryVariant> swap;

    setUp(() async {
      dish = await sausage();
      swap = (await rig.adaptations.automaticPortions(
        dish,
        household: _home(),
      ))!.variants;
    });

    DishPortions at(
      WeeklyMenuPlan week, {
      PortionHousehold? home,
      Recipe? recipe,
    }) => (home ?? _home()).portionsAt(
      week,
      week.entries.single,
      recipe ?? dish,
    );

    test('one portion is Elsas and the rest is as written', () {
      final portions = at(_week(dish, swap));
      expect(portions.rest, isEmpty);
      final group = portions.groups.single;
      expect(group.share.names, ['elsa']);
      expect(group.share.portions, 1);
      expect(group.share.total, 4);
      expect(portions.shown.single.share, group.share);
      expect(
        DishPortionRules.portionsFit(
          _week(dish, swap),
          _week(dish, swap).entries.single,
          dish,
          _home(),
          const {},
        ),
        isTrue,
      );
    });

    test('nobody gets the swap when the one who needs it is not there', () {
      final week = _week(
        dish,
        swap,
        middag: {
          DayOfWeek.mon: ['malin'],
        },
      );
      expect(at(week).groups, isEmpty);
      expect(at(week).shown, isEmpty);
    });

    test('eating alone, all of it is theirs', () {
      final week = _week(
        dish,
        swap,
        middag: {
          DayOfWeek.mon: ['elsa'],
        },
      );
      final share = at(week).groups.single.share;
      expect(share.portions, share.total);
    });

    test('with fewer portions than people nobody is told whose is whose', () {
      expect(
        at(_week(dish, swap), recipe: dish.copyWith(portions: 1)).groups,
        isEmpty,
      );
    });

    test('with the setting off the swap is not cooked', () {
      expect(at(_week(dish, swap), home: _home(on: false)).shown, isEmpty);
    });

    test('the dish as a whole never reads vegetarian by one portion', () {
      expect(
        DishAdaptations.judgeCooked(SwappedDish.asCooked(dish, swap), swap, {
          'vegetarisk',
        }),
        isNot(AdaptedVerdict.free),
      );
    });

    test('the calendar marks it for nobody, and marks it when the setting is '
        'turned off', () {
      MealAllergenScope scope(PortionHousehold home) => MealAllergenScope(
        household: _avoids(diets: {'vegetarisk'}),
        portions: home,
      );
      final week = _week(dish, swap);
      expect(
        scope(_home()).entrySafeWith(
          dish,
          week.entries.single,
          const {},
          plan: week,
        ),
        isTrue,
      );
      expect(
        scope(_home(on: false)).entrySafeWith(
          dish,
          week.entries.single,
          const {},
          plan: week,
        ),
        isFalse,
      );
    });

    test(
      'never warns of more than the same dish without a swap would',
      () async {
        final withMilk = await sausage(more: const ['2 dl mjölk']);
        final swapped = (await rig.adaptations.automaticPortions(
          withMilk,
          household: _home(),
        ))!.variants;
        final guest = {
          'bo': _avoids(allergens: {'mjölk'}),
        };
        bool safe(
          Set<String> household,
          Map<String, UserAllergenPreferences> p,
        ) {
          final week = _week(withMilk, swapped);
          return MealAllergenScope(
            household: _avoids(diets: {'vegetarisk'}, allergens: household),
            portions: _home(more: p),
          ).entrySafeWith(withMilk, week.entries.single, const {}, plan: week);
        }

        // Bo is not among those the household's menu is filtered for.
        expect(safe(const {}, guest), isTrue);
        expect(safe(const {'mjölk'}, guest), isFalse);
        // Told after the people were read: it may be anyone's.
        expect(safe(const {'mjölk'}, const {}), isFalse);
      },
    );
  });

  group('the swap a person makes', () {
    Future<PortionOffer?> offer(
      Recipe dish, {
      PortionMeal? meal,
      Set<String> keys = const {'vegetarisk'},
    }) => rig.adaptations.portionOffer(
      dish,
      keys: keys,
      rows: const [0],
      meal: meal ?? (eaters: [_elsa], people: 2, cooked: 4),
    );

    test('can be for the one who needs it', () async {
      final got = (await offer(await sausage()))!;
      expect(got.who.single.memberId, 'elsa');
      expect(got.needs, {
        0: {'vegetarisk'},
      });
    });

    test('is for the whole dish while a picked food is not one that is '
        'cooked apart', () async {
      final dish =
          (await rig.dish('d1', [
            '600 g kycklingfilé',
            '4 dl ris',
            '2 msk sojasås',
          ])).copyWith(
            title: 'Kyckling med ris',
            instructions: ['Koka riset.', 'Stek kycklingen i sojasåsen.'],
            portions: 4,
          );
      final kim = _eater('kim', allergens: {'gluten'});
      final vm = AdaptDishViewModel(
        recipe: dish,
        variants: const [],
        adaptations: rig.adaptations,
        avoided: () async => _avoids(allergens: {'gluten'}),
        pantry: () async => const [],
        search: (_) async => const [],
        meal: () async => (eaters: [kim], people: 2, cooked: 4),
      );
      addTearDown(vm.dispose);
      await vm.load();
      final card = vm.first!.firstWhere(
        (c) => c.adaptation.keys.contains('gluten'),
      );
      expect(card.swaps.keys, [2]);
      expect(card.offer, isNull);
      expect(card.portionFor, isNull);
      expect(
        await rig.adaptations.automaticPortions(
          dish,
          household: _home(eaters: [kim]),
        ),
        isNull,
      );
    });

    test('is for the whole dish when that is all there is', () async {
      final dish = await sausage();
      expect(await offer(await sausage(title: 'Korvgryta')), isNull);
      expect(await offer(dish, keys: const {'mjölk'}), isNull);
      expect(
        await offer(dish, meal: (eaters: [_elsa], people: 1, cooked: 4)),
        isNull,
      );
      expect(
        await offer(dish, meal: (eaters: [_elsa], people: 2, cooked: 1)),
        isNull,
      );
    });
  });

  test('two people are served by the fewest needs', () {
    final both = [
      _eater('a', allergens: {'mjölk'}),
      _eater('b', allergens: {'mjölk', 'laktos'}),
    ];
    expect(DishPortionRules.needsCovering(both, {'mjölk', 'laktos'}), {
      'mjölk',
    });
    expect(
      DishPortionRules.needsCovering(
        [
          _eater('a', allergens: {'mjölk'}),
          _eater('b', diets: {'vegansk'}),
        ],
        {'mjölk', 'vegansk'},
      ),
      {'mjölk', 'vegansk'},
    );
  });
}
