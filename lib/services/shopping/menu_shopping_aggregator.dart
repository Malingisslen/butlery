// lib/services/shopping/menu_shopping_aggregator.dart

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/free_from_marks.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/ingredients/product_marks.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/shopping_aisle.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/services/shopping/shopping_origin_parts.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/ingredient_quantity.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/utils/text/unit_converter.dart';

export 'package:butlery/services/shopping/shopping_origin_parts.dart'
    show ShoppingPlacementSlot;

part 'shopping_merge_groups.dart';

/// BUT-956: one aggregated shopping line produced from the week's recipes.
class AggregatedShoppingItem {
  /// Display name — the first-seen original casing of the ingredient name.
  final String name;

  /// Summed amount, or null when the source lines carry no usable quantity.
  final double? amount;

  /// Empty for unit-less lines.
  final String unit;

  /// ShoppingCategory constant from [ShoppingAisle].
  final String category;

  /// How many ingredient lines went into this line.
  final int sourceCount;

  /// How many placements contributed to this line. A recipe that names one
  /// ingredient on two lines is still one.
  final int recipeCount;

  /// BUT-2304: further amounts of the same ingredient whose units could not
  /// be converted into [unit] ("100 g" + "3 dl"), kept visible on the one row.
  final List<({double amount, String unit})> extraAmounts;

  /// The registry entry every source line with an id agreed on, or null
  /// when none had one or two disagreed.
  final String? ingredientId;

  /// BUT-2485: the dishes this line is for, one entry per placement and unit,
  /// in placement order, unbounded. [ShoppingItemOrigins.of] bounds them when
  /// a row is written.
  final List<ShoppingItemOrigin> origins;

  const AggregatedShoppingItem({
    required this.name,
    this.amount,
    required this.unit,
    required this.category,
    required this.sourceCount,
    this.recipeCount = 1,
    this.extraAmounts = const [],
    this.ingredientId,
    this.origins = const [],
  });
}

/// BUT-1613: one recipe placement to aggregate, with the presence-derived
/// [factor] its numeric amounts are multiplied by (1.0 = unchanged). The same
/// recipe planned at two placements with different presence counts appears as
/// two entries at two factors, so each scales independently before the shared
/// name|unit merge sums them.
typedef ScaledRecipe = ({Recipe recipe, double factor});

/// BUT-956: pure aggregation of the week's recipe ingredients into shopping
/// lines. Deterministic, no LLM, no IO.
///
/// Rules:
/// - Quantities sum when the normalized name matches AND the units are either
///   identical ("2 dl mjöl" + "1 dl mjöl" → "3 dl mjöl") or compatible within
///   the same measurement family (BUT-1278: "3 dl" + "200 ml" → "500 ml";
///   "1 kg" + "300 g" → "1.3 kg"). A count sums with a count, whether it is
///   written "3 ägg" or "2 st ägg" (BUT-2639).
/// - BUT-1613: each placement's numeric amounts are multiplied by its [factor]
///   before summing. Amount-less lines carry no quantity, so a factor can never
///   scale one to zero or drop it — they always pass through present and
///   un-summed. A positive amount times a positive factor stays positive, so a
///   real ingredient never becomes a zero-quantity line.
/// - [IngredientQuantity.shoppingLine] reads each line's amount: a range
///   counts at its highest value, and a line stating no amount aggregates by
///   name into a single amount-less line — present, un-summed.
/// - BUT-2630: [ShoppingLineCleaner] reads the name and unit before they are
///   compared and shown.
/// - Name key: [IngredientIdentity.nameKey], so "Mjöl" and "mjol" merge;
///   display keeps the first-seen casing.
class MenuShoppingAggregator {
  const MenuShoppingAggregator._();

  static final String _water = IngredientIdentity.nameKey('vatten');

  /// P6-U02: the aggregation the merge sheet (#inkopmerge) reads, with the
  /// numbers its summary shows.
  ///
  /// [mergeDuplicates] and [convertUnits] are the sheet's first two switches
  /// ("Slå samman dubbletter",
  /// "Konvertera enheter"). With [mergeDuplicates] off every ingredient line
  /// stays its own row, as written. Conversion only ever joins rows of the
  /// same ingredient, so with merging off it has nothing to join and does
  /// nothing (an interpretation: the drawing shows both switches on).
  ///
  /// [slots], when given, holds the day and meal of the placement at the same
  /// index. A [slots] of another length is ignored, so the origins carry
  /// recipes without days rather than the wrong days. The same goes for
  /// [weeks], each placement's ISO week (BUT-2548).
  ///
  /// BUT-2483: a line the recipe offers as a choice ("smör eller margarin")
  /// is written as one alternative, at the line's amount and unit: the one
  /// [choices] holds for the placement at the same index, else the first
  /// ([EntryChoices.shoppingNames]). A [choices] of another length is
  /// ignored, as [slots] is. A swapped row (BUT-2488) is written as it is
  /// cooked, with the swap's own amount. A swap on one person's portion
  /// splits its row: the written food for the others and the swap for them,
  /// each at its part of the dish.
  static MenuShoppingAggregation aggregateForMerge(
    List<ScaledRecipe> placements, {
    bool mergeDuplicates = true,
    bool convertUnits = true,
    List<ShoppingPlacementSlot>? slots,
    List<List<EntryVariant>>? choices,
    List<String>? weeks,
  }) {
    final slotOf = slots != null && slots.length == placements.length
        ? slots
        : null;
    final choiceOf = choices != null && choices.length == placements.length
        ? choices
        : null;
    // Keyed by "<normalizedName>|<normalizedUnit>"; amount-less entries use
    // the unit-less key.
    final byKey = <String, _Accumulator>{};
    var rawRows = 0;

    for (final (index, placement) in placements.indexed) {
      final variants = choiceOf?[index] ?? const <EntryVariant>[];
      final cooked = SwappedRows.shown(placement.recipe, variants);
      final chosen = EntryChoices.shoppingNames(cooked, variants);
      // One entry per ingredient line, structured or raw-only — the facade
      // getter guarantees alignment and fallback, so a row's position is its
      // index in `core.ingredients`, the index a choice line names.
      for (final (:row, :entry, :part, :isSwap) in _split(cooked, variants)) {
        final factor = placement.factor * part;
        final line = IngredientQuantity.shoppingLine(entry);
        final alternative = isSwap ? null : chosen[row];
        final amount = line.amount;
        final hasAmount = amount != null;
        final (name: displayName, :unit) = ShoppingLineCleaner.clean(
          alternative ?? line.name,
          unit: line.unit,
          hasAmount: hasAmount,
          raw: alternative == null ? entry.raw : '',
        );
        if (displayName.isEmpty) continue;
        final nameKey = IngredientIdentity.nameKey(displayName);
        // Use the same exact identity as the pantry check. Mineral water
        // and coconut water are separate products.
        if (nameKey == _water) continue;
        rawRows++;
        final isCount = PantryUnitFactor.isCount(unit);
        final sumUnit = isCount ? '' : unit;
        // Merging off: the row counter keeps every line apart.
        final key = mergeDuplicates ? '$nameKey|$sumUnit' : '$rawRows';

        final acc = byKey.putIfAbsent(
          key,
          () => _Accumulator(
            displayName: displayName,
            nameKey: nameKey,
            unit: unit,
            order: byKey.length,
          ),
        );
        // "st" when any line says it, whichever dish comes first.
        if (isCount && unit.isNotEmpty) acc.unit = unit;
        acc.sourceCount++;
        acc.placements.add(index);
        acc.origins.add(
          index,
          hasAmount ? amount * factor : null,
          unit,
          // The others still get what the recipe says, so nothing is bought
          // in its place.
          insteadOf: isSwap
              ? null
              : _swappedFrom(
                  placement.recipe,
                  cooked,
                  row,
                  alternative,
                  nameKey,
                ),
        );
        // The line's registry id names the line as written, which may be
        // another alternative than the one written here.
        if (entry.ingredientId case final id? when alternative == null) {
          acc.ingredientIds.add(id);
        }
        if (hasAmount) {
          // BUT-1613: scale the numeric amount by the placement factor. Never
          // round here — the summed double is displayed downstream; a tiny
          // fraction is honest, a zeroed line is not.
          // BUT-2067: a sum of PRODUCTS, and `acc.sum` reaches
          // `UnifiedShoppingItem.amount` through
          // `menu_shopping_list_generator.dart`. Guarded on the running total
          // rather than on the operands, because both can be finite while the
          // total is not.
          acc.sum = QuantityParser.finiteQuantityOr1(
            acc.sum + amount * factor,
            'menu_shopping_aggregator week scaling',
          );
          acc.hasAmount = true;
        }
      }
    }

    // BUT-2795: unify Swedish & English rows that map cleanly to the same
    // canonical ingredientId (and share the exact same free-from/product/shelf
    // attributes) before unit conversion and cross-unit folding.
    final grouped = mergeDuplicates
        ? _groupByCanonicalId(byKey.values)
        : byKey.values;

    final converted = _ConversionCount();
    final merged = mergeDuplicates && convertUnits
        ? _mergeCompatibleUnits(grouped, converted)
        : grouped;

    // BUT-2304: whatever pass 2 could not join (weight vs volume, a unit-less
    // count) still names one ingredient, so it shares one row.
    final folded = mergeDuplicates ? _foldByName(merged) : merged;

    final items =
        folded
            .map(
              (acc) => AggregatedShoppingItem(
                name: acc.displayName,
                amount: acc.hasAmount ? acc.sum : null,
                unit: acc.unit,
                category: _bestAisle(acc),
                sourceCount: acc.sourceCount,
                recipeCount: acc.placements.length,
                extraAmounts: acc.extraAmounts,
                ingredientId: acc.ingredientId,
                origins: acc.origins.build(
                  (i) => placements[i].recipe,
                  slotOf,
                  weeks?.length == placements.length ? weeks : null,
                ),
              ),
            )
            .toList()
          // Stable, shopping-friendly order: by category, then name.
          ..sort((a, b) {
            final byCategory = a.category.compareTo(b.category);
            if (byCategory != 0) return byCategory;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
    return MenuShoppingAggregation(
      items: items,
      rawRowCount: rawRows,
      convertedCount: converted.value,
    );
  }

  /// [cooked]'s lines as they are bought, each with the part of the dish it is
  /// for: a line some portions have another food on is followed by that food,
  /// and left out when nobody eats it as written.
  static Iterable<({int row, RecipeIngredient entry, double part, bool isSwap})>
  _split(Recipe cooked, List<EntryVariant> variants) sync* {
    for (final (row, entry) in cooked.structuredIngredients.indexed) {
      // A swap two needs explain for the same people is bought once.
      final swaps = {
        for (final v in variants)
          if (v.isPortionSwap && v.ingredientIndex == row)
            if (v.share case final share? when share.total > 0)
              (v.chosen, share.group): (food: v.chosen, share: share),
      }.values;
      final others = swaps.fold(
        swaps.firstOrNull?.share.total ?? 1,
        (left, s) => left - s.share.portions,
      );
      if (swaps.isEmpty) {
        yield (row: row, entry: entry, part: 1, isSwap: false);
        continue;
      }
      if (others > 0) {
        yield (
          row: row,
          entry: entry,
          part: others / swaps.first.share.total,
          isSwap: false,
        );
      }
      for (final (:food, :share) in swaps) {
        yield (
          row: row,
          entry: StructuredIngredientDeriver.derive(food),
          part: share.portions / share.total,
          isSwap: true,
        );
      }
    }
  }
}

/// P6-U02: the aggregated rows and the numbers the merge sheet shows.
class MenuShoppingAggregation {
  const MenuShoppingAggregation({
    required this.items,
    required this.rawRowCount,
    required this.convertedCount,
  });

  /// The rows after merging, sorted by category and name.
  final List<AggregatedShoppingItem> items;

  /// Ingredient lines before any merging ("5 rätter ger 24 rader").
  final int rawRowCount;

  /// Rows that were joined into a row written in another unit.
  final int convertedCount;

  /// Rows that merging removed ("6 slås samman").
  int get mergedCount => rawRowCount - items.length;
}

class _ConversionCount {
  int value = 0;
}

class _Accumulator {
  _Accumulator({
    required this.displayName,
    required this.nameKey,
    required this.unit,
    required this.order,
  }) : groupKey = nameKey,
       allDisplayNames = [displayName];
  final String displayName;
  final String nameKey;
  String groupKey;
  final List<String> allDisplayNames;
  String unit;

  /// BUT-2304: first-seen position in pass 1.
  final int order;
  double sum = 0;
  bool hasAmount = false;
  int sourceCount = 0;
  List<({double amount, String unit})> extraAmounts = const [];

  /// Every registry id the joined lines carried.
  final Set<String> ingredientIds = {};

  /// The index of every placement a joined line came from.
  final Set<int> placements = {};

  /// BUT-2485: what each placement asks of this line.
  final ShoppingOriginParts origins = ShoppingOriginParts();

  String? get ingredientId =>
      ingredientIds.length == 1 ? ingredientIds.single : null;
}

/// BUT-1278: in-progress merge of compatible-unit lines for one ingredient,
/// accumulated in the family base unit (ml or g).
class _MergeGroup {
  _MergeGroup({required this.firstSeen, required this.baseUnit});

  /// Keeps the first-seen display casing for the merged line.
  final _Accumulator firstSeen;

  /// The family base unit ('ml' or 'g') the group accumulates in.
  final String baseUnit;
  double baseQuantity = 0;
  int sourceCount = 0;

  /// The unit each joined row was written in, one entry per row.
  final List<String> memberUnits = [];
  final Set<String> ingredientIds = {};
  final Set<int> placements = {};
  final List<ShoppingOriginParts> origins = [];
  final List<String> allDisplayNames = [];

  _Accumulator toAccumulator() {
    // Sum lives in the base unit; convert up to the most readable Swedish
    // unit for display (e.g. 1300 g → 1.3 kg).
    final display =
        _asSpoons() ??
        SmartUnitConverter.convertToReadableUnit(baseQuantity, baseUnit);
    return _Accumulator(
        displayName: firstSeen.displayName,
        nameKey: firstSeen.nameKey,
        unit: display.unit,
        order: firstSeen.order,
      )
      ..groupKey = firstSeen.groupKey
      ..sum = display.quantity
      ..hasAmount = true
      ..sourceCount = sourceCount
      ..placements.addAll(placements)
      ..origins.addAll(origins)
      ..ingredientIds.addAll(ingredientIds)
      ..allDisplayNames.addAll(allDisplayNames);
  }

  static const _spoonMl = {'msk': 15.0, 'tsk': 5.0, 'krm': 1.0};

  /// BUT-2304: nobody shops for sugar in centiliters, so a total written only
  /// in spoons stays in spoons instead of reading "3 cl socker". The largest
  /// spoon that measures it in half steps wins, except that half a msk reads
  /// as 1.5 tsk.
  ConvertedMeasurement? _asSpoons() {
    if (memberUnits.isEmpty || !memberUnits.every(_spoonMl.containsKey)) {
      return null;
    }
    // "¼ tsk" written in one spoon stays in it, not "1/12 msk" (i09).
    final only = memberUnits.toSet();
    if (only.length == 1) {
      return ConvertedMeasurement(
        baseQuantity / _spoonMl[only.first]!,
        only.first,
      );
    }
    for (final (unit, ml, least) in const [
      ('msk', 15.0, 1.0),
      ('tsk', 5.0, 0.5),
      ('krm', 1.0, 0.5),
    ]) {
      final count = baseQuantity / ml;
      final halves = count * 2;
      if (count >= least && (halves - halves.roundToDouble()).abs() < 1e-9) {
        return ConvertedMeasurement(count, unit);
      }
    }
    return ConvertedMeasurement(baseQuantity / 15, 'msk');
  }
}
