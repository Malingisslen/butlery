/// BUT-2485: the week's merge keeps what each dish asks of a row (recipe, day,
/// meal, amount) instead of dropping it, and the row the week writes carries
/// that, and the pantry's mark, in fields of their own rather than the note.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/shopping_origin_parts.dart';

Recipe _recipe(String id, String title, List<RecipeIngredient> entries) =>
    Recipe(
      core: RecipeCore(
        id: id,
        title: title,
        description: '',
        ingredients: entries.map((e) => e.raw).toList(),
        structuredIngredients: entries,
        instructions: const ['x'],
        mealType: 'Middag',
      ),
      type: RecipeType.personal,
    );

RecipeIngredient _ing(double? amount, String unit, String name) =>
    RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: '${amount ?? ''} $unit $name',
    );

ShoppingPlacementSlot _at(DayOfWeek day, ShoppingOriginMeal meal) =>
    (day: day, meal: meal);

final _gryta = _recipe('gryta', 'Kycklinggryta', [
  _ing(300, 'g', 'kycklingfilé'),
  _ing(1, 'st', 'gul lök'),
  _ing(2, 'dl', 'grädde'),
]);
final _tacos = _recipe('tacos', 'Tacos', [
  _ing(1, 'st', 'gul lök'),
  _ing(1, 'msk', 'grädde'),
]);

final _paj = _recipe('paj', 'Ostpaj', [_ing(50, 'g', 'grädde')]);

AggregatedShoppingItem _row(MenuShoppingAggregation agg, String name) =>
    agg.items.singleWhere((i) => i.name == name);

void main() {
  group('the aggregator carries the dishes', () {
    test('each placement gives the row its recipe, day, meal and amount', () {
      final agg = MenuShoppingAggregator.aggregateForMerge(
        [
          (recipe: _gryta, factor: 2.0),
          (recipe: _tacos, factor: 1.0),
        ],
        slots: [
          _at(DayOfWeek.mon, ShoppingOriginMeal.middag),
          _at(DayOfWeek.wed, ShoppingOriginMeal.lunch),
        ],
      );

      expect(_row(agg, 'gul lök').origins, const [
        ShoppingItemOrigin(
          recipeId: 'gryta',
          recipeName: 'Kycklinggryta',
          day: DayOfWeek.mon,
          meal: ShoppingOriginMeal.middag,
          amount: 2,
          unit: 'st',
        ),
        ShoppingItemOrigin(
          recipeId: 'tacos',
          recipeName: 'Tacos',
          day: DayOfWeek.wed,
          meal: ShoppingOriginMeal.lunch,
          amount: 1,
          unit: 'st',
        ),
      ]);
    });

    test('an amount joined into another unit keeps the unit its recipe '
        'wrote', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        (recipe: _gryta, factor: 1.0),
        (recipe: _tacos, factor: 1.0),
      ]);
      final gradde = _row(agg, 'grädde');

      expect(
        gradde.origins.map((o) => (o.recipeId, o.amount, o.unit)),
        [('gryta', 2.0, 'dl'), ('tacos', 1.0, 'msk')],
      );
    });

    test('the same dish on two days is one dish with two origins', () {
      final agg = MenuShoppingAggregator.aggregateForMerge(
        [
          (recipe: _gryta, factor: 1.0),
          (recipe: _gryta, factor: 1.0),
        ],
        slots: [
          _at(DayOfWeek.mon, ShoppingOriginMeal.middag),
          _at(DayOfWeek.thu, ShoppingOriginMeal.middag),
        ],
      );
      final kyckling = _row(agg, 'kycklingfilé');
      final bounded = ShoppingItemOrigins.of(kyckling.origins);

      expect(kyckling.amount, 600);
      expect(kyckling.origins.map((o) => (o.day, o.amount)), [
        (DayOfWeek.mon, 300.0),
        (DayOfWeek.thu, 300.0),
      ]);
      expect(bounded.dishCount, 1);
    });

    test('a recipe naming the ingredient twice in one unit is one origin', () {
      final pannkaka = _recipe('pannkaka', 'Pannkakor', [
        _ing(3, 'dl', 'mjölk'),
        _ing(2, 'dl', 'mjölk'),
      ]);

      final agg = MenuShoppingAggregator.aggregateForMerge([
        (recipe: pannkaka, factor: 1.0),
      ]);

      expect(
        _row(agg, 'mjölk').origins.map((o) => (o.recipeId, o.amount, o.unit)),
        [('pannkaka', 5.0, 'dl')],
      );
    });

    test('a line with no amount names its dish with no amount', () {
      final salt = _recipe('soppa', 'Soppa', [_ing(null, '', 'salt')]);

      final origin = _row(
        MenuShoppingAggregator.aggregateForMerge([(recipe: salt, factor: 1.0)]),
        'salt',
      ).origins.single;

      expect(origin.recipeName, 'Soppa');
      expect(origin.amount, isNull);
    });

    test('slots of the wrong length give dishes without days, never the '
        'wrong days', () {
      final agg = MenuShoppingAggregator.aggregateForMerge(
        [
          (recipe: _gryta, factor: 1.0),
          (recipe: _tacos, factor: 1.0),
        ],
        slots: [_at(DayOfWeek.fri, ShoppingOriginMeal.middag)],
      );

      expect(
        _row(agg, 'gul lök').origins.map((o) => (o.recipeId, o.day, o.meal)),
        [('gryta', null, null), ('tacos', null, null)],
      );
    });

    test('merging off keeps one origin on each row', () {
      final agg = MenuShoppingAggregator.aggregateForMerge(
        [
          (recipe: _gryta, factor: 1.0),
          (recipe: _tacos, factor: 1.0),
        ],
        mergeDuplicates: false,
      );

      final lok = agg.items.where((i) => i.name == 'gul lök').toList();
      expect(lok.map((r) => r.origins.single.recipeId), ['gryta', 'tacos']);
    });

    test('the dish name is the recipe title, chosen in one place', () {
      expect(ShoppingOriginParts.nameOf(_gryta), 'Kycklinggryta');
    });
  });

  group('the row the week writes', () {
    MenuShoppingMergePreview preview(
      List<PantryItem> pantry, {
      List<Recipe>? recipes,
    }) => MenuShoppingMergePlanner.preview(
      MenuShoppingSource(
        week: DateTime(2026, 12, 7),
        placements: [
          for (final r in recipes ?? [_gryta, _tacos]) (recipe: r, factor: 1.0),
        ],
        slots: [
          for (final (i, _) in (recipes ?? [_gryta, _tacos]).indexed)
            _at(DayOfWeek.values[i], ShoppingOriginMeal.middag),
        ],
        recipeCount: 2,
      ),
      MenuShoppingPantry.read(pantry),
      const MenuShoppingMergeOptions(),
    );

    PantryItem pantry(
      String name, {
      double? quantity,
      String unit = 'st',
      int daysAgo = 1,
    }) => PantryItem(
      id: 'p-$name',
      ingredientName: name,
      quantity: quantity,
      unit: unit,
      location: PantryLocation.pantry,
      // Bought yesterday, so fresh food still counts (BUT-2491).
      addedAt: clock.now().subtract(Duration(days: daysAgo)),
    );

    test('has no note: no "2 recept", no "+ 50 g", no pantry mark', () {
      final rows = {
        for (final line in preview(
          [
            pantry('grädde', daysAgo: 6),
          ],
          recipes: [_gryta, _tacos, _paj],
        ).lines)
          line.name: line.toWeekItem(),
      };

      expect(rows.values.map((r) => r.note), everyElement(isNull));
      expect(rows['gul lök']!.origins!.dishCount, 2);
      // Weight cannot join volume, so 50 g is an extra amount.
      expect(rows['grädde']!.origins!.extraAmounts, [
        (amount: 50.0, unit: 'g'),
      ]);
      expect(rows['grädde']!.origins!.dishCount, 3);
      expect(rows['grädde']!.pantryMark, isNull);
      expect(rows['kycklingfilé']!.pantryMark, isNull);
    });

    test('carries each pantry mark as its own field', () {
      for (final (mark, expected) in [
        (MenuShoppingPantryMark.none, null),
        (MenuShoppingPantryMark.checkDate, ShoppingRowPantryMark.checkDate),
      ]) {
        final line = MenuShoppingMergeLine(
          name: 'mjölk',
          amount: 1,
          unit: 'l',
          category: 'dairy',
          sourceCount: 1,
          mark: mark,
        );
        expect(line.toWeekItem().pantryMark, expected, reason: '$mark');
      }
    });

    test('the recipe button\'s row carries the dishes as fields and no mark '
        'for an unsure item (part 3)', () {
      final line = preview(
        [pantry('grädde', daysAgo: 6)],
        recipes: [_gryta],
      ).lines.singleWhere((l) => l.name == 'grädde');

      final item = line.toItem();
      expect(item.note, isNull);
      expect(item.pantryMark, isNull);
      expect(item.origins!.entries.single.recipeId, _gryta.id);
    });
  });
}
