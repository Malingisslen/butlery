/// BUT-2488 del 5: each portion is judged by what its eater avoids, and the
/// suggested week keeps a portion swap only when every portion is free.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/suggested_swap_fill.dart';

import '../../../test_support/party_fixtures.dart';
import 'dish_swap_fixtures.dart';

const _cream = '2 dl grädde';

UserAllergenPreferences _avoids(Set<String> allergens) =>
    UserAllergenPreferences(
      trackedAllergens: allergens,
      trackedDietary: const {},
      includeUnknownInMenu: true,
    );

EntryVariant _portion(String chosen) => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(_cream),
  chosen: chosen,
  kind: EntryVariantKind.portionSwap,
  reasonKey: 'mjölk',
);

/// Malin, and Elsa who gets the swap on her portion.
PortionHousehold _home(
  Set<String> elsa, {
  Set<String> malin = const {},
}) => PortionHousehold(
  on: true,
  eaters: [PortionEater(memberId: 'elsa', allergens: elsa, diets: const {})],
  people: {'malin': _avoids(malin), 'elsa': _avoids(elsa)},
);

WeeklyMenuPlan _week(
  Recipe recipe,
  EntryVariant swap, {
  DateTime? monday,
  WeekParties? parties,
}) => WeeklyMenuPlan(
  id: 'w',
  userId: 'malin',
  weekStartDate: monday ?? DateTime(2026, 12, 21),
  parties: parties,
  entries: [
    WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
      variants: [swap],
    ),
  ],
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

void main() {
  late SwapRig rig;
  late Recipe dish;

  setUp(() async {
    rig = await SwapRig.create();
    dish = await rig.dish('d1', [_cream, '4 dl ris']);
  });
  tearDown(() => rig.dispose());

  Future<void> read(EntryVariant swap) async {
    await SwappedDish.whenRead(dish, [swap]);
    await SwappedDish.whenRead(dish, SwappedRows.withPortion([swap], [swap]));
  }

  Future<({bool unsafe, bool unchecked})> verdict(
    String chosen, {
    required Set<String> elsa,
    Set<String>? household,
  }) async {
    final swap = _portion(chosen);
    await read(swap);
    final marks = MealAllergenScope(
      household: _avoids(household ?? elsa),
      portions: _home(elsa),
    ).entryVerdicts(_week(dish, swap), (_) => dish);
    return (
      unsafe: marks.unsafe.contains('e1'),
      unchecked: marks.unchecked.contains('e1'),
    );
  }

  group('a portion on the calendar', () {
    test('holding an allergen its eater avoids is unsafe', () async {
      expect(await verdict('2 dl havregrädde', elsa: {'mjölk'}), (
        unsafe: false,
        unchecked: false,
      ));
      expect(await verdict('2 dl havregrädde', elsa: {'mjölk', 'gluten'}), (
        unsafe: true,
        unchecked: false,
      ));
    });

    test('of a food nobody can read is unchecked, whatever unknown dishes '
        'the household lets through', () async {
      expect(await verdict('2 dl zhoug', elsa: {'mjölk'}), (
        unsafe: false,
        unchecked: true,
      ));
    });

    test('is held to a need told after the people were read', () async {
      expect(
        await verdict(
          '2 dl havregrädde',
          elsa: {'mjölk'},
          household: {'mjölk', 'gluten'},
        ),
        (unsafe: true, unchecked: false),
      );
    });
  });

  test('a party still marks the guests\' "innehåller" when the household '
      'member who avoids it too has a swap on their portion', () async {
    const flour = '1 dl vetemjöl';
    final recipe = await rig.dish('d2', [flour, '4 dl ris']);
    final swap = EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(flour),
      chosen: '1 dl majsmjöl',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'gluten',
    );
    await SwappedDish.whenRead(recipe, [swap]);
    await SwappedDish.whenRead(
      recipe,
      SwappedRows.withPortion([swap], [swap]),
    );
    final week = _week(recipe, swap);
    final scope = MealAllergenScope(
      household: _avoids({'gluten'}),
      portions: _home({'gluten'}),
    );

    final without = scope.entryVerdicts(week, (_) => recipe);
    // Far ahead: a need ends when its day has passed.
    final party = scope.entryVerdicts(
      _week(
        recipe,
        swap,
        monday: partyMonday,
        parties: {
          DayOfWeek.mon: {'gluten'},
        },
      ),
      (_) => recipe,
    );

    // Premise: at home only the one portion holds gluten back.
    expect(without.unsafe, isEmpty);
    expect(party.unsafe, {'e1'});
  });

  group('the suggested week', () {
    Future<bool> keeps(PortionHousehold home) async {
      final swap = _portion('2 dl havregrädde');
      await read(swap);
      final week = _week(dish, swap);
      final kept = SuggestedSwapFill(
        {
          dish.id: SuggestedSwap(
            variants: [swap],
            freeOf: const {},
            onPortion: true,
          ),
        },
        householdId: null,
        on: true,
        portions: home,
      ).keepFree(week, {'e1'}, (_) => dish);
      final fits = DishPortionRules.portionsFit(
        week,
        week.entries.single,
        dish,
        home,
        const {},
      );
      expect(kept.removed.isEmpty, fits);
      expect(kept.plan.entries.isEmpty, !fits);
      return fits;
    }

    test('keeps a dish where every portion is free', () async {
      expect(await keeps(_home({'mjölk'})), isTrue);
    });

    test('drops it when the portion is not free for its eater', () async {
      expect(await keeps(_home({'mjölk', 'gluten'})), isFalse);
    });

    test('drops it when the rest is not free for the others', () async {
      expect(await keeps(_home({'mjölk'}, malin: {'mjölk'})), isFalse);
    });
  });
}
