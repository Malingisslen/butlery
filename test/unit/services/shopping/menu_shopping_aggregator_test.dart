/// BUT-956 + BUT-1613: menu→shopping aggregation.
///
/// Intent: planning a week with two recipes that both need flour yields ONE
/// summed line instead of duplicates — and nothing the user needs to buy is
/// ever silently dropped, however unparseable the ingredient line.
///
/// BUT-1613 layered presence-driven QUANTITY SCALING on top: each recipe
/// placement carries a `factor` (present-count / authored-portions) that scales
/// its numeric amounts BEFORE the shared name|unit merge sums them. The new
/// group pins the scaling itself.
library;

import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';

Recipe _recipe(String id, List<RecipeIngredient> entries) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: entries.map((e) => e.raw).toList(),
    structuredIngredients: entries,
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

/// One placement at [factor] (default 1.0 = unscaled). The default keeps every
/// pre-BUT-1613 behaviour test asserting the SAME numbers it always did.
ScaledRecipe _p(Recipe r, [double factor = 1.0]) => (recipe: r, factor: factor);

List<AggregatedShoppingItem> _aggregate(List<ScaledRecipe> placements) =>
    MenuShoppingAggregator.aggregateForMerge(placements).items;

void main() {
  group('shopping amounts and tap water (BUT-2787)', () {
    for (final derive in [false, true]) {
      List<AggregatedShoppingItem> products(List<String> lines) => _aggregate([
        _p(
          _recipe('r', [
            for (final line in lines)
              derive
                  ? StructuredIngredientDeriver.derive(line)
                  : RecipeIngredient.rawOnly(line),
          ]),
        ),
      ]);
      test('written range reaches the upper end (derived $derive)', () {
        final item = products(['2 till 3 dl mjölk']).single;
        expect(item.name, 'mjölk');
        expect(item.amount, 3);
        expect(item.unit, 'dl');
      });
      test('about qualifies the amount, not the name (derived $derive)', () {
        final item = products(['about 2 cups flour']).single;
        expect(item.name, 'vetemjöl');
        // One US cup is 237 ml. The default list displays decilitres.
        expect(item.amount, 4.74);
        expect(item.unit, 'dl');
        const line = 'about 2 cups flour';
        final asWritten = MenuShoppingAggregator.aggregateForMerge([
          _p(
            _recipe('cup', [
              derive
                  ? StructuredIngredientDeriver.derive(line)
                  : RecipeIngredient.rawOnly(line),
            ]),
          ),
        ], convertUnits: false).items.single;
        expect(asWritten.name, 'vetemjöl');
        expect(asWritten.unit, 'cup');
        expect(asWritten.amount, 2);
      });
      test('skip plain water only (derived $derive)', () {
        final rows = products([
          '1 dl vatten',
          '2 cups water',
          '1 dl mineralvatten',
          '2 dl coconut water',
        ]);
        expect(
          rows.map((item) => item.name),
          unorderedEquals(['mineralvatten', 'coconut water']),
        );
      });
    }
  });

  group('MenuShoppingAggregator (BUT-956)', () {
    test('same ingredient + same unit across recipes sums into one line', () {
      // The ticket's marquee case: 2 dl mjöl + 1 dl mjöl → 3 dl mjöl.
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjöl',
              raw: '2 dl mjöl',
            ),
          ]),
        ),
        _p(
          _recipe('r2', const [
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'mjöl',
              raw: '1 dl mjöl',
            ),
          ]),
        ),
      ]);
      expect(items, hasLength(1));
      expect(items.single.amount, 3);
      expect(items.single.unit, 'dl');
      expect(items.single.sourceCount, 2);
    });

    test('sections are IGNORED — same ingredient in Deg + Fyllning merges '
        'into one shopping line (PR #211)', () {
      // A kanelbulle has smör in both Deg and Fyllning; the shopper buys one
      // amount of butter. The aggregator keys on name|unit, never section.
      final items = _aggregate([
        _p(
          _recipe('kanelbullar', const [
            RecipeIngredient(
              amount: 75,
              unit: 'g',
              name: 'smör',
              raw: '75 g smör',
              section: 'Deg',
            ),
            RecipeIngredient(
              amount: 50,
              unit: 'g',
              name: 'smör',
              raw: '50 g smör',
              section: 'Fyllning',
            ),
          ]),
        ),
      ]);
      expect(items, hasLength(1), reason: 'sections must not split the line');
      expect(items.single.amount, 125);
      expect(items.single.unit, 'g');
    });

    test('Swedish-character variants merge ("Mjöl" + "mjol")', () {
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'Mjöl',
              raw: '2 dl Mjöl',
            ),
          ]),
        ),
        _p(
          _recipe('r2', const [
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'mjol',
              raw: '1 dl mjol',
            ),
          ]),
        ),
      ]);
      expect(items, hasLength(1));
      expect(items.single.amount, 3);
      expect(
        items.single.name,
        'Mjöl',
        reason: 'display keeps first-seen casing',
      );
    });

    test('same ingredient across DIFFERENT FAMILIES (weight vs volume) is one '
        'row carrying both amounts, never a converted sum', () {
      // Cross-FAMILY conversion (g↔dl) needs a density we don't have, so the
      // amounts are not summed (BUT-1278); BUT-2304 puts them on ONE row.
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 200,
              unit: 'g',
              name: 'mjöl',
              raw: '200 g mjöl',
            ),
          ]),
        ),
        _p(
          _recipe('r2', const [
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'mjöl',
              raw: '1 dl mjöl',
            ),
          ]),
        ),
      ]);
      expect(items, hasLength(1));
      expect(items.single.amount, 200);
      expect(items.single.unit, 'g');
      expect(items.single.extraAmounts, [(amount: 1.0, unit: 'dl')]);
      expect(items.single.sourceCount, 2);
    });

    test(
      'BUT-1278: compatible VOLUME units merge into one line (3 dl + 200 ml)',
      () {
        // The ticket's marquee case: 3 dl + 200 ml is 500 ml of the same thing —
        // one line, not two. Display reduces to the readable Swedish unit (5 dl).
        final items = _aggregate([
          _p(
            _recipe('r1', const [
              RecipeIngredient(
                amount: 3,
                unit: 'dl',
                name: 'grädde',
                raw: '3 dl grädde',
              ),
            ]),
          ),
          _p(
            _recipe('r2', const [
              RecipeIngredient(
                amount: 200,
                unit: 'ml',
                name: 'grädde',
                raw: '200 ml grädde',
              ),
            ]),
          ),
        ]);
        expect(
          items,
          hasLength(1),
          reason: 'compatible volume units must collapse to one line',
        );
        final line = items.single;
        expect(line.sourceCount, 2);
        // 3 dl (300 ml) + 200 ml = 500 ml; convertToReadableUnit prefers dl.
        expect(line.unit, 'dl');
        expect(
          line.amount,
          closeTo(5, 1e-9),
          reason: '300 ml + 200 ml = 500 ml = 5 dl',
        );
      },
    );

    test(
      'BUT-1278: compatible WEIGHT units merge into one line (1 kg + 300 g)',
      () {
        final items = _aggregate([
          _p(
            _recipe('r1', const [
              RecipeIngredient(
                amount: 1,
                unit: 'kg',
                name: 'potatis',
                raw: '1 kg potatis',
              ),
            ]),
          ),
          _p(
            _recipe('r2', const [
              RecipeIngredient(
                amount: 300,
                unit: 'g',
                name: 'potatis',
                raw: '300 g potatis',
              ),
            ]),
          ),
        ]);
        expect(items, hasLength(1));
        final line = items.single;
        // 1000 g + 300 g = 1300 g → 1.3 kg.
        expect(line.unit, 'kg');
        expect(line.amount, closeTo(1.3, 1e-9));
        expect(line.sourceCount, 2);
      },
    );

    test('BUT-1278: spoon volumes fold into the volume family (2 msk + 1 dl '
        'olja)', () {
      // 2 msk = 30 ml, 1 dl = 100 ml → 130 ml. Proves the Swedish spoon
      // equivalences participate in volume merging.
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'msk',
              name: 'olja',
              raw: '2 msk olja',
            ),
          ]),
        ),
        _p(
          _recipe('r2', const [
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'olja',
              raw: '1 dl olja',
            ),
          ]),
        ),
      ]);
      expect(items, hasLength(1));
      // 30 ml + 100 ml = 130 ml → 1.3 dl.
      expect(items.single.unit, 'dl');
      expect(items.single.amount, closeTo(1.3, 1e-9));
    });

    test(
      'BUT-2304: a total written only in spoons stays in spoons, never cl',
      () {
        RecipeIngredient line(double amount, String unit, String name) =>
            RecipeIngredient(
              amount: amount,
              unit: unit,
              name: name,
              raw: '$amount $unit $name',
            );
        final items = _aggregate([
          _p(
            _recipe('r1', [
              line(2, 'msk', 'socker'),
              line(1, 'msk', 'soja'),
              line(1, 'tsk', 'citronsaft'),
              line(3, 'krm', 'salt'),
            ]),
          ),
          _p(
            _recipe('r2', [
              line(1, 'msk', 'socker'),
              line(1, 'tsk', 'soja'),
              line(0.5, 'tsk', 'citronsaft'),
            ]),
          ),
        ]);
        final byName = {for (final item in items) item.name: item};
        // 3 msk = 45 ml, which the generic display would show as 4.5 cl.
        expect(byName['socker']!.unit, 'msk');
        expect(byName['socker']!.amount, closeTo(3, 1e-9));
        // 1 msk + 1 tsk = 20 ml: not whole msk, so 4 tsk.
        expect(byName['soja']!.unit, 'tsk');
        expect(byName['soja']!.amount, closeTo(4, 1e-9));
        expect(byName['citronsaft']!.unit, 'tsk');
        expect(byName['citronsaft']!.amount, closeTo(1.5, 1e-9));
        expect(byName['salt']!.unit, 'krm');
        expect(byName['salt']!.amount, closeTo(3, 1e-9));
      },
    );

    test(
      'BUT-1278: unit-less counts ("st") still only sum on exact unit match, '
      'never merged via a family',
      () {
        // "st" has no measurement family — it must keep the original
        // exact-unit-string behavior (sums when identical, separate otherwise).
        final items = _aggregate([
          _p(
            _recipe('r1', const [
              RecipeIngredient(
                amount: 2,
                unit: 'st',
                name: 'ägg',
                raw: '2 ägg',
              ),
            ]),
          ),
          _p(
            _recipe('r2', const [
              RecipeIngredient(
                amount: 3,
                unit: 'st',
                name: 'ägg',
                raw: '3 ägg',
              ),
            ]),
          ),
        ]);
        expect(items, hasLength(1));
        expect(items.single.amount, 5);
        expect(items.single.unit, 'st');
      },
    );

    test('raw-only lines land on the list with the amount they state, never '
        'dropped', () {
      final items = _aggregate([
        _p(_recipe('r1', [RecipeIngredient.rawOnly('en nypa salt')])),
        _p(
          _recipe('r2', const [
            RecipeIngredient(name: 'vitlöksklyftor', raw: '1-2 vitlöksklyftor'),
          ]),
        ),
      ]);
      expect(items, hasLength(2));
      // "en nypa" states one pinch; "1-2" is bought at its top (Malin
      // 2026-10-30), however the line was stored.
      final byName = {for (final i in items) i.name: i};
      expect(byName['salt']?.amount, 1);
      expect(byName['salt']?.unit, 'nypa');
      expect(byName['vitlök']?.amount, 2);
      expect(byName['vitlök']?.unit, 'klyfta');
    });

    test('amount-less duplicates collapse to one line by name', () {
      final items = _aggregate([
        _p(_recipe('r1', [RecipeIngredient.rawOnly('salt')])),
        _p(_recipe('r2', [RecipeIngredient.rawOnly('salt')])),
      ]);
      expect(items, hasLength(1));
      expect(items.single.sourceCount, 2);
    });

    test('legacy recipe (no structured data) still contributes via the '
        'raw-only fallback', () {
      // Recipe WITHOUT structuredIngredients — the facade getter degrades to
      // rawOnly entries; the aggregation must include them.
      final legacy = Recipe(
        core: RecipeCore(
          id: 'legacy',
          title: 'legacy',
          description: '',
          ingredients: ['2 dl mjölk'],
          instructions: const ['x'],
          mealType: 'Middag',
        ),
        type: RecipeType.personal,
      );
      final items = _aggregate([_p(legacy)]);
      expect(items, hasLength(1));
      expect(items.single.name, 'mjölk');
      expect(items.single.amount, 2);
      expect(items.single.unit, 'dl');
    });

    test('output is grouped by category then name (stable shopping order)', () {
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 1,
              unit: 'l',
              name: 'mjölk',
              raw: '1 l mjölk',
            ),
            RecipeIngredient(
              amount: 2,
              unit: 'st',
              name: 'äpple',
              raw: '2 st äpple',
            ),
            RecipeIngredient(
              amount: 1,
              unit: 'st',
              name: 'gurka',
              raw: '1 st gurka',
            ),
          ]),
        ),
      ]);
      final categories = items.map((i) => i.category).toList();
      final sorted = [...categories]..sort();
      expect(categories, sorted, reason: 'category-major ordering');
    });

    test('blank ingredient names are skipped (never produce empty lines)', () {
      final items = _aggregate([
        _p(_recipe('r1', [RecipeIngredient.rawOnly('   ')])),
      ]);
      expect(items, isEmpty);
    });
  });

  group('MenuShoppingAggregator presence scaling (BUT-1613)', () {
    test('a factor of 0.5 halves — and 3.0 triples — a numeric amount', () {
      // Proves: the placement factor multiplies the authored amount. "st" has
      // no measurement family so it passes through the merge unchanged — the
      // clean lens on the scale math without unit re-display noise.
      final halved = _aggregate([
        _p(
          _recipe('r', const [
            RecipeIngredient(amount: 4, unit: 'st', name: 'ägg', raw: '4 ägg'),
          ]),
          0.5,
        ),
      ]);
      expect(halved.single.amount, closeTo(2, 1e-9));
      expect(halved.single.unit, 'st');

      final tripled = _aggregate([
        _p(
          _recipe('r', const [
            RecipeIngredient(amount: 2, unit: 'st', name: 'ägg', raw: '2 ägg'),
          ]),
          3.0,
        ),
      ]);
      expect(tripled.single.amount, closeTo(6, 1e-9));
    });

    test('the SAME recipe at two placements with DIFFERENT factors scales '
        'per-placement BEFORE the name|unit merge sums them', () {
      // The core BUT-1613 guarantee: "4 dl mjölk" cooked at full presence
      // (factor 1.0 → 4 dl) plus the same dish again at half presence
      // (factor 0.5 → 2 dl) must buy 6 dl — NOT 4 dl (merge-then-scale) and
      // NOT 8 dl (a single factor applied twice). Only scale-then-merge is 6.
      final r = _recipe('r', const [
        RecipeIngredient(
          amount: 4,
          unit: 'dl',
          name: 'mjölk',
          raw: '4 dl mjölk',
        ),
      ]);
      final items = _aggregate([_p(r, 1.0), _p(r, 0.5)]);
      expect(items, hasLength(1));
      expect(
        items.single.amount,
        closeTo(6, 1e-9),
        reason: '4 dl × 1.0 + 4 dl × 0.5 = 6 dl (scale each, then sum)',
      );
      expect(items.single.unit, 'dl');
      expect(items.single.sourceCount, 2);
    });

    test(
      'an amount-less line is UNCHANGED by any factor and never dropped',
      () {
        // "salt efter smak" carries no quantity, so no factor — however small —
        // can scale it toward zero or drop it. It must survive present + amount
        // null regardless of the placement factor.
        final items = _aggregate([
          _p(
            _recipe('r', [RecipeIngredient.rawOnly('salt efter smak')]),
            0.1,
          ),
        ]);
        expect(items, hasLength(1), reason: 'the amount-less line must remain');
        expect(items.single.name, 'salt efter smak');
        expect(
          items.single.amount,
          isNull,
          reason: 'no amount to scale — a factor cannot zero or drop it',
        );
      },
    );

    test('a small factor against a real amount stays a POSITIVE line, never '
        'zeroed or dropped', () {
      // A positive amount times a positive factor is positive: "1 dl" at
      // factor 0.125 is a real (if tiny) quantity the shopper still needs —
      // it must land present with amount > 0, not rounded away to 0 or dropped.
      // (Unit/exact value are intentionally left unasserted: the compatible-
      // unit merge may re-display 12.5 ml, and pinning that would break on a
      // display refactor without changing the "still positive, still there"
      // behaviour this test exists to prove.)
      final items = _aggregate([
        _p(
          _recipe('r', const [
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'grädde',
              raw: '1 dl grädde',
            ),
          ]),
          0.125,
        ),
      ]);
      expect(items, hasLength(1));
      expect(
        items.single.amount,
        greaterThan(0),
        reason: 'positive amount × positive factor stays positive',
      );
    });

    test('compatible-unit merging still works ACROSS scaled placements', () {
      // Scaling happens before the family merge, so two placements that scale
      // into the same volume family still collapse to one line: "4 dl" at
      // factor 0.5 (→ 2 dl = 200 ml) + "300 ml" at factor 1.0 = 500 ml = 5 dl.
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 4,
              unit: 'dl',
              name: 'grädde',
              raw: '4 dl grädde',
            ),
          ]),
          0.5,
        ),
        _p(
          _recipe('r2', const [
            RecipeIngredient(
              amount: 300,
              unit: 'ml',
              name: 'grädde',
              raw: '300 ml grädde',
            ),
          ]),
        ),
      ]);
      expect(
        items,
        hasLength(1),
        reason: 'scaled placements in one family must still merge',
      );
      expect(items.single.unit, 'dl');
      expect(
        items.single.amount,
        closeTo(5, 1e-9),
        reason: '(4 dl × 0.5 = 200 ml) + 300 ml = 500 ml = 5 dl',
      );
      expect(items.single.sourceCount, 2);
    });

    // BUT-2067: `acc.sum` is read by `menu_shopping_list_generator.dart` and
    // written straight into `UnifiedShoppingItem.amount` — its `?? 1` covers
    // null only, so a non-finite total passes straight through to the field.
    //
    // The unit is `st` and that is load-bearing: it has no measurement family,
    // so `toCanonicalBase` returns null and the row goes down the passthrough
    // branch, where the merge cannot touch it. With `dl` this case passes even
    // with the guard below deleted — the merge's own guard catches the
    // Infinity and falls back to the SAME 1.0, so the assertion holds by the
    // wrong route. Two guards sharing one fallback constant is what makes that
    // invisible.
    test('a week total that overflows falls back to 1.0', () {
      final huge = double.maxFinite;
      final items = _aggregate([
        _p(
          _recipe('r1', [
            RecipeIngredient(
              amount: huge,
              unit: 'st',
              name: 'mjöl',
              raw: '$huge st mjöl',
            ),
          ]),
        ),
        _p(
          _recipe('r2', [
            RecipeIngredient(
              amount: huge,
              unit: 'st',
              name: 'mjöl',
              raw: '$huge st mjöl',
            ),
          ]),
        ),
      ]);

      expect(items, hasLength(1));
      expect(
        items.single.amount!.isFinite,
        isTrue,
        reason:
            'a non-finite amount renders as the word "Infinity" and '
            '`parseSwedishDecimal` then refuses to read it back',
      );
      expect(items.single.amount, 1.0);
    });

    // ONE row, no sum. `toCanonicalBase` multiplies dl by 100 on the way to
    // ml, so this overflows inside the unit merge — after the guard on the
    // per-recipe total has already passed it as finite.
    test('a single row that overflows the unit conversion falls back', () {
      final items = _aggregate([
        _p(
          _recipe('r1', [
            const RecipeIngredient(
              amount: 1e307,
              unit: 'dl',
              name: 'mjölk',
              raw: '1e307 dl mjölk',
            ),
          ]),
        ),
      ]);

      expect(items, hasLength(1));
      expect(
        items.single.amount!.isFinite,
        isTrue,
        reason:
            'x100 into ml overflows a finite dl total, and RecipeIngredient '
            'parses its amount with a bare num.tryParse — one imported row is '
            'enough',
      );
      expect(items.single.amount, 1.0);
    });

    test('an ordinary week total is untouched', () {
      final items = _aggregate([
        _p(
          _recipe('r1', const [
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjöl',
              raw: '2 dl mjöl',
            ),
          ]),
          2,
        ),
      ]);

      expect(items.single.amount, 4.0);
    });
  });
  group('MenuShoppingAggregator cross-unit fold (BUT-2304)', () {
    RecipeIngredient ing(double? amount, String unit, String name) =>
        RecipeIngredient(
          amount: amount,
          unit: unit,
          name: name,
          raw: '${amount ?? ''} $unit $name',
        );

    test('grams and a unit-less count fold, first-seen casing kept', () {
      final items = _aggregate([
        _p(_recipe('r1', [ing(100, 'g', 'parmesanost')])),
        _p(_recipe('r2', [ing(1, '', 'Parmesanost')])),
      ]);
      expect(items, hasLength(1));
      expect(items.single.name, 'parmesanost');
      expect(items.single.amount, 100);
      expect(items.single.unit, 'g');
      expect(items.single.extraAmounts, [(amount: 1.0, unit: '')]);
    });

    test('weight and volume fold into one row', () {
      final items = _aggregate([
        _p(_recipe('r1', [ing(350, 'g', 'vetemjöl')])),
        _p(_recipe('r2', [ing(3, 'dl', 'vetemjöl')])),
      ]);
      expect(items, hasLength(1));
      expect(items.single.extraAmounts, [(amount: 3.0, unit: 'dl')]);
    });

    test('an amount-less row adds no visible amount', () {
      final items = _aggregate([
        _p(_recipe('r1', [ing(null, '', 'salt')])),
        _p(_recipe('r2', [ing(2, 'tsk', 'salt')])),
      ]);
      expect(items, hasLength(1));
      expect(items.single.amount, 2);
      expect(items.single.unit, 'tsk');
      expect(items.single.extraAmounts, isEmpty);
      expect(items.single.sourceCount, 2);
    });

    test('mergeDuplicates off keeps the rows apart', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(100, 'g', 'parmesanost')])),
        _p(_recipe('r2', [ing(1, '', 'parmesanost')])),
      ], mergeDuplicates: false);
      expect(agg.items, hasLength(2));
      expect(agg.items.every((i) => i.extraAmounts.isEmpty), isTrue);
    });

    test('the fold counts as merged, not converted', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(350, 'g', 'vetemjöl')])),
        _p(_recipe('r2', [ing(3, 'dl', 'vetemjöl')])),
      ]);
      expect(agg.mergedCount, 1);
      expect(agg.convertedCount, 0);
    });
  });

  group('one spelling per unit (kärnflöde steg 3, p09/i08/i09)', () {
    List<AggregatedShoppingItem> aggregate(List<String> lines) => _aggregate([
      for (final (i, line) in lines.indexed)
        _p(_recipe('r$i', [StructuredIngredientDeriver.derive(line)])),
    ]);

    test('"matsked" and "msk" are one unit and sum', () {
      final items = aggregate(['1 matsked olja', '1 msk olja']);
      expect(items, hasLength(1));
      expect(items.single.amount, 2);
      expect(items.single.unit, 'msk');
    });

    test('"styck" and "st" are one unit and sum', () {
      final items = aggregate(['2 styck ägg', '3 st ägg']);
      expect(items, hasLength(1));
      expect(items.single.amount, 5);
      expect(items.single.unit, 'st');
    });

    test('a small amount written in one spoon stays in that spoon', () {
      final items = aggregate(['¼ tsk salt']);
      expect(items.single.amount, 0.25);
      expect(items.single.unit, 'tsk');
    });

    test('mixed spoons still join', () {
      final items = aggregate(['1 tsk kanel', '1 msk kanel']);
      expect(items.single.amount, 4);
      expect(items.single.unit, 'tsk');
    });

    test('a preparation word or a plural is the same row', () {
      // One row per ingredient, so the pantry is counted against it once.
      final items = aggregate([
        '1 lök',
        '2 hackade lökar',
        '2 tomater',
        '1 tomat',
      ]);
      expect(items, hasLength(2));
      expect(items.map((i) => i.amount), [3, 3]);
    });
  });

  group('registry id on merged lines', () {
    RecipeIngredient ing(
      double amount,
      String unit,
      String name, {
      String? id,
    }) => RecipeIngredient(
      amount: amount,
      unit: unit,
      name: name,
      raw: '$amount $unit $name',
      ingredientId: id,
    );

    List<AggregatedShoppingItem> aggregate(List<RecipeIngredient> lines) =>
        _aggregate([
          for (final (i, line) in lines.indexed) _p(_recipe('r$i', [line])),
        ]);

    test('lines that agree on the id keep it', () {
      final items = aggregate([
        ing(2, 'dl', 'mellanmjölk', id: 'milk'),
        ing(1, 'dl', 'mellanmjölk', id: 'milk'),
      ]);
      expect(items.single.amount, 3);
      expect(items.single.ingredientId, 'milk');
    });

    test('a line without an id does not veto the one that has it', () {
      final items = aggregate([
        ing(2, 'dl', 'mellanmjölk'),
        ing(1, 'dl', 'mellanmjölk', id: 'milk'),
      ]);
      expect(items.single.sourceCount, 2);
      expect(items.single.ingredientId, 'milk');
    });

    test('lines with no id at all stay without one', () {
      final items = aggregate([ing(2, 'dl', 'mjölk'), ing(1, 'dl', 'mjölk')]);
      expect(items.single.ingredientId, isNull);
    });

    test('two different ids on one merged row give no id', () {
      // "bringa" is one name key for beef and lamb; guessing either would
      // let the pantry cover a cut the recipe does not use.
      final items = aggregate([
        ing(500, 'g', 'bringa', id: 'beef-brisket'),
        ing(300, 'g', 'bringa', id: 'lamb-brisket'),
      ]);
      expect(items, hasLength(1));
      expect(items.single.ingredientId, isNull);
    });

    test('the id survives converting dl and ml into one amount', () {
      final items = aggregate([
        ing(2, 'dl', 'mellanmjölk', id: 'milk'),
        ing(50, 'ml', 'mellanmjölk', id: 'milk'),
      ]);
      expect(items, hasLength(1));
      expect(items.single.amount, closeTo(2.5, 1e-9));
      expect(items.single.ingredientId, 'milk');
    });

    test('the id survives the weight-and-volume fold', () {
      final items = aggregate([
        ing(350, 'g', 'vetemjöl', id: 'wheat-flour'),
        ing(3, 'dl', 'vetemjöl'),
      ]);
      expect(items, hasLength(1));
      expect(items.single.extraAmounts, [(amount: 3.0, unit: 'dl')]);
      expect(items.single.ingredientId, 'wheat-flour');
    });

    test('the fold does not hide a disagreement', () {
      final items = aggregate([
        ing(350, 'g', 'bringa', id: 'beef-brisket'),
        ing(3, 'dl', 'bringa', id: 'lamb-brisket'),
      ]);
      expect(items, hasLength(1));
      expect(items.single.ingredientId, isNull);
    });
  });

  group('what a row counts (kärnflöde steg 8C)', () {
    RecipeIngredient ing(double amount, String unit, String name) =>
        RecipeIngredient(
          amount: amount,
          unit: unit,
          name: name,
          raw: '$amount $unit $name',
        );

    test('one recipe naming milk on two lines is one recipe, two lines', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(2, 'dl', 'mjölk'), ing(1, 'dl', 'mjölk')])),
      ]);

      expect(agg.items.single.sourceCount, 2);
      expect(agg.items.single.recipeCount, 1);
    });

    test('two placements naming milk are two recipes', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(2, 'dl', 'mjölk'), ing(1, 'dl', 'mjölk')])),
        _p(_recipe('r2', [ing(1, 'dl', 'mjölk')])),
      ]);

      expect(agg.items.single.sourceCount, 3);
      expect(agg.items.single.recipeCount, 2);
    });

    test('the same recipe placed twice counts twice', () {
      final recipe = _recipe('r1', [ing(2, 'dl', 'mjölk')]);

      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(recipe),
        _p(recipe),
      ]);

      expect(agg.items.single.recipeCount, 2);
    });

    test('the count survives a fold of units that cannot join', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(100, 'g', 'smör'), ing(2, 'msk', 'smör')])),
      ]);

      expect(agg.items.single.extraAmounts, hasLength(1));
      expect(agg.items.single.recipeCount, 1);
    });

    test('a plural lands in the aisle of its plain form', () {
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(3, '', 'morötter'), ing(2, '', 'paprikor')])),
      ]);

      expect(agg.items.map((i) => i.category).toSet(), {ShoppingCategory.veg});
    });

    test('a name whose plain form is unknown keeps its own aisle', () {
      // "fryst" is dropped as a preparation word, and "mandel" alone is
      // not in an aisle, so only the full name knows it is frozen.
      final agg = MenuShoppingAggregator.aggregateForMerge([
        _p(_recipe('r1', [ing(1, 'dl', 'fryst mandel')])),
      ]);

      expect(agg.items.single.category, ShoppingCategory.frozen);
    });
  });
}
