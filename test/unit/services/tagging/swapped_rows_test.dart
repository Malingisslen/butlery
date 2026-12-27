/// Which rows a week's swaps replace (BUT-2488). Everything that lists,
/// deducts or boxes a dish reads this, so a swap it cannot place must say so
/// instead of passing as the written recipe.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

const _cream = '2 dl vispgrädde';
const _oat = '2 dl havregrädde';

EntryVariant _swap(
  String chosen, {
  int at = 0,
  String line = _cream,
  bool auto = false,
  String? personId,
}) => EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: at,
  lineHash: LineChoices.hashOf(line),
  chosen: chosen,
  auto: auto,
  personId: personId,
);

Recipe _recipe({
  List<String> rows = const [_cream, '1 gul lök'],
  String title = 'Sås',
}) =>
    Recipe.personal(
      title: title,
      description: '',
      ingredients: rows,
      instructions: const ['Koka.'],
      mealType: 'middag',
      portions: 4,
      timeMinutes: 10,
    ).copyWith(
      structuredIngredients: [
        for (final (i, row) in rows.indexed)
          StructuredIngredientDeriver.derive(
            row,
          ).copyWithSection(i == 0 ? 'Sås' : null),
      ],
    );

final _dish = _recipe();

WeeklyMenuPlan _week(List<List<EntryVariant>> dishes) => WeeklyMenuPlan(
  id: 'u_2026-W50',
  userId: 'u',
  weekStartDate: DateTime(2026, 12, 7),
  entries: [
    for (final (i, variants) in dishes.indexed)
      WeeklyMenuPlanEntry(
        id: 'e$i',
        day: DayOfWeek.values[i],
        slot: MealSlot.middag,
        recipeId: _dish.id,
        recipeTitle: 'Sås',
        variants: variants,
      ),
  ],
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

void main() {
  final recipe = _dish;

  group('read', () {
    for (final auto in [true, false]) {
      test('a whole row takes the row\'s place, auto $auto', () {
        final read = SwappedRows.read(recipe, [_swap(_oat, auto: auto)]);
        expect(read.rows, {0: _oat});
        expect(read.readable, isTrue);
      });
    }

    test('a choice is not a swap', () {
      final read = SwappedRows.read(recipe, [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(_cream),
          chosen: 'margarin',
          reasonKey: 'mjölk',
        ),
      ]);
      expect(read.rows, isEmpty);
      expect(read.readable, isTrue);
    });

    test('a swap that cannot be read makes the dish unreadable', () {
      final read = SwappedRows.read(recipe, const [BoxSwaps.unreadable]);
      expect(read.readable, isFalse);
    });

    test('one person\'s portion is not the whole dish', () {
      final read = SwappedRows.read(recipe, [_swap(_oat, personId: 'p1')]);
      expect(read.rows, isEmpty);
      expect(read.readable, isFalse);
    });

    test('two different swaps on one row are unreadable', () {
      final read = SwappedRows.read(recipe, [
        _swap(_oat),
        _swap('2 dl sojagrädde'),
      ]);
      expect(read.readable, isFalse);
    });

    test('a rewritten row drops the swap before cooking, and makes cooked '
        'food unreadable', () {
      final rewritten = _recipe(rows: const ['3 dl mjölk', '1 gul lök']);
      final planned = SwappedRows.read(rewritten, [_swap(_oat)]);
      expect(planned.rows, isEmpty);
      expect(planned.readable, isTrue);

      final cooked = SwappedRows.read(rewritten, [
        _swap(_oat),
      ], alreadyCooked: true);
      expect(cooked.rows, isEmpty);
      expect(cooked.readable, isFalse);
    });

    test('a row that is gone counts as rewritten', () {
      final cooked = SwappedRows.read(_recipe(rows: const ['1 gul lök']), [
        _swap('1 msk olja', at: 1, line: _cream),
      ], alreadyCooked: true);
      expect(cooked.readable, isFalse);
    });

    test('an app-made swap the table no longer offers lapses before cooking '
        'only', () {
      final swap = _swap('2 dl tapetklister', auto: true);
      expect(SwappedRows.read(recipe, [swap]).rows, isEmpty);
      expect(SwappedRows.read(recipe, [swap]).readable, isTrue);
      expect(
        SwappedRows.read(recipe, [swap], alreadyCooked: true).readable,
        isFalse,
      );
    });
  });

  group('forBox', () {
    test('keeps the row and its hash, without who or why', () {
      expect(SwappedRows.forBox(recipe, [_swap(_oat, auto: true)]), [
        _swap(_oat),
      ]);
    });

    test('says when one of several cannot be named', () {
      expect(
        SwappedRows.forBox(recipe, [_swap(_oat), BoxSwaps.unreadable]),
        [_swap(_oat), BoxSwaps.unreadable],
      );
    });

    test('a dish without swaps keeps none', () {
      expect(SwappedRows.forBox(recipe, const []), isEmpty);
    });
  });

  group('cookedIn', () {
    test('the way it was cooked', () {
      expect(
        SwappedRows.cookedIn(
          _week([
            [_swap(_oat)],
          ]),
          recipe,
        ),
        [_swap(_oat)],
      );
    });

    test('cooked twice the same way is still known', () {
      expect(
        SwappedRows.cookedIn(
          _week([
            [_swap(_oat)],
            [_swap(_oat, auto: true)],
          ]),
          recipe,
        ),
        [_swap(_oat)],
      );
    });

    test('cooked in two ways is unreadable', () {
      expect(
        SwappedRows.cookedIn(
          _week([
            [_swap(_oat)],
            const [],
          ]),
          recipe,
        ),
        [BoxSwaps.unreadable],
      );
    });
  });

  group('shown', () {
    test('both row lists hold the swap, and its part of the recipe stays', () {
      final shown = SwappedRows.shown(recipe, [_swap(_oat)]);
      expect(shown.core.ingredients, [_oat, '1 gul lök']);
      final entry = shown.structuredIngredients.first;
      expect(entry.name, 'havregrädde');
      expect((entry.amount, entry.unit), (2, 'dl'));
      expect(entry.section, 'Sås');
      expect(
        shown.structuredIngredients[1],
        recipe.structuredIngredients[1],
      );
      expect(shown.core.ingredientsNormalized, isNull);
      expect(recipe.core.ingredients.first, _cream);
    });

    test('nothing swapped is the recipe itself', () {
      expect(identical(SwappedRows.shown(recipe, const []), recipe), isTrue);
    });
  });

  group('a swap on one portion', () {
    EntryVariant portion({int at = 0, String line = _cream}) => EntryVariant(
      kind: EntryVariantKind.portionSwap,
      ingredientIndex: at,
      lineHash: LineChoices.hashOf(line),
      chosen: _oat,
      reasonKey: 'mjölk',
    );
    final rewritten = _recipe(rows: const ['2 dl grädde', '1 gul lök']);

    test('makes the dish unreadable as a whole, also food already cooked', () {
      for (final cooked in [false, true]) {
        final read = SwappedRows.read(_dish, [
          portion(),
        ], alreadyCooked: cooked);
        expect(read.rows, isEmpty);
        expect(read.readable, isFalse, reason: 'cooked $cooked');
      }
    });

    test('lapses when its row is rewritten or gone', () {
      expect(SwappedRows.portionsIn(_dish, [portion()]), hasLength(1));
      expect(SwappedRows.portionsIn(rewritten, [portion()]), isEmpty);
      expect(SwappedRows.portionsIn(_dish, [portion(at: 2)]), isEmpty);
    });

    test('counts as one portion down to a dish cooked for one', () {
      for (final (portions, counted) in [(1, true), (0, false)]) {
        final read = SwappedRows.unreadAsOne(_dish, [portion()], portions);
        expect(
          read.single.share?.portions,
          counted ? 1 : null,
          reason: 'cooked for $portions',
        );
      }
    });

    test('takes its row\'s place and keeps what cannot be read there', () {
      final unreadable = EntryVariant(
        kind: EntryVariantKind.unreadable,
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(_cream),
        chosen: '',
      );
      final onions = _swap('1 röd lök', at: 1, line: '1 gul lök');
      final mine = SwappedRows.withPortion(
        [_swap('2 dl sojagrädde'), unreadable, onions, portion()],
        [portion()],
      );
      expect(
        [for (final v in mine) (v.kind, v.chosen)],
        [
          (EntryVariantKind.unreadable, ''),
          (EntryVariantKind.swap, '1 röd lök'),
          (EntryVariantKind.swap, _oat),
        ],
      );
    });
  });
}
