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

  /// What [recipe] names first on [row] when the list writes something else:
  /// another alternative of its choice line, or the row's swap in [cooked].
  static String? _swappedFrom(
    Recipe recipe,
    Recipe cooked,
    int row,
    String? alternative,
    String nameKey,
  ) {
    final swapped =
        cooked.core.ingredients[row] != recipe.core.ingredients[row];
    if (alternative == null && !swapped) return null;
    final first =
        EntryChoices.lineAt(recipe, row)?.alternatives.first.name ??
        (swapped
            ? IngredientQuantity.shoppingLine(
                recipe.structuredIngredients[row],
              ).name
            : null);
    if (first == null) return null;
    final cleaned = ShoppingLineCleaner.clean(first).name;
    return IngredientIdentity.nameKey(cleaned) == nameKey ? null : cleaned;
  }

  /// BUT-2795: assigns a shared [groupKey] to accumulators that carry the same
  /// unambiguous canonical `ingredientId` across different `nameKey`s (e.g. a
  /// Swedish and an English recipe asking for the same ingredient) AND share
  /// identical free-from, product-mark, and shelf-state attributes. Then merges
  /// any same-unit rows that now share a [groupKey].
  static List<_Accumulator> _groupByCanonicalId(
    Iterable<_Accumulator> rows,
  ) {
    final list = rows.toList();
    // Propagate an unambiguous id across rows of the same nameKey (e.g. one
    // line with id + one line without id in another unit).
    final idsByName = <String, Set<String>>{};
    for (final row in list) {
      idsByName.putIfAbsent(row.nameKey, () => {}).addAll(row.ingredientIds);
    }

    String? canonicalKeyFor(_Accumulator row) {
      final id =
          row.ingredientId ??
          (idsByName[row.nameKey]?.length == 1
              ? idsByName[row.nameKey]!.single
              : null);
      if (id == null || id.isEmpty) return null;
      return 'id:$id|${_safetySignature(row.displayName, id)}';
    }

    final namesPerCanonical = <String, Set<String>>{};
    for (final row in list) {
      final ck = canonicalKeyFor(row);
      if (ck != null) {
        namesPerCanonical.putIfAbsent(ck, () => {}).add(row.nameKey);
      }
    }

    // Only promote to canonical-id grouping when multiple distinct nameKeys
    // actually meet on the same (ingredientId, safetySignature); single-name
    // rows keep their nameKey so existing same-name disagreement rules (e.g.
    // "bringa" beef vs lamb) remain untouched.
    final byGroupUnit = <String, _Accumulator>{};
    for (final row in list) {
      final ck = canonicalKeyFor(row);
      final groupKey = ck != null && (namesPerCanonical[ck]?.length ?? 0) > 1
          ? ck
          : row.nameKey;
      row.groupKey = groupKey;
      final isCount = PantryUnitFactor.isCount(row.unit);
      final sumUnit = isCount ? '' : row.unit;
      final unitKey = '$groupKey|$sumUnit';
      final existing = byGroupUnit[unitKey];
      if (existing == null) {
        byGroupUnit[unitKey] = row;
      } else {
        if (isCount && row.unit.isNotEmpty) existing.unit = row.unit;
        existing.sourceCount += row.sourceCount;
        existing.placements.addAll(row.placements);
        existing.origins.addAll([row.origins]);
        existing.ingredientIds.addAll(row.ingredientIds);
        existing.allDisplayNames.addAll(row.allDisplayNames);
        if (row.hasAmount) {
          existing.sum = QuantityParser.finiteQuantityOr1(
            existing.sum + row.sum,
            'menu_shopping_aggregator canonical id merge',
          );
          existing.hasAmount = true;
        }
      }
    }
    return byGroupUnit.values.toList();
  }

  /// Attributes that must match before two differently-named rows with the
  /// same `ingredientId` may merge: allergen/free-from marks, plant/brand
  /// marks, shelf states (fresh vs dried vs frozen vs smoked vs crushed), and
  /// distinct non-default colours (red vs yellow onion, black vs white beans).
  /// A state/colour already pinned by [ingredientId] itself (e.g. `white` in
  /// `cabbage-white` for "vitkål" + "white cabbage") is ignored.
  static String _safetySignature(String displayName, String ingredientId) {
    final freeFrom = FreeFromMarks.of(displayName).marks.join(',');
    final product = ProductMarks.join(ProductMarks.of(displayName).marks);
    final idParts = ingredientId.toLowerCase().split('-').toSet();
    final tokens = displayName
        .toLowerCase()
        .split(RegExp(r'[^a-zåäöéèü]+'))
        .where((t) => t.isNotEmpty);
    final shelf = <String>{};
    for (final token in tokens) {
      final tag = _canonicalShelfState[token];
      if (tag != null && !idParts.contains(tag)) shelf.add(tag);
    }
    final sortedShelf = shelf.toList()..sort();
    return '$freeFrom|$product|${sortedShelf.join(',')}';
  }

  static const _canonicalShelfState = {
    // Fresh vs dried vs frozen vs smoked vs crushed (Swedish + English)
    'färsk': 'fresh',
    'färskt': 'fresh',
    'färska': 'fresh',
    'fresh': 'fresh',
    'torkad': 'dried',
    'torkat': 'dried',
    'torkade': 'dried',
    'frystorkad': 'dried',
    'frystorkat': 'dried',
    'frystorkade': 'dried',
    'dried': 'dried',
    'fryst': 'frozen',
    'frysta': 'frozen',
    'djupfryst': 'frozen',
    'djupfrysta': 'frozen',
    'frozen': 'frozen',
    'rökt': 'smoked',
    'rökta': 'smoked',
    'smoked': 'smoked',
    'krossad': 'crushed',
    'krossat': 'crushed',
    'krossade': 'crushed',
    'crushed': 'crushed',
    'passerad': 'pureed',
    'passerat': 'pureed',
    'passerade': 'pureed',
    'inlagd': 'pickled',
    'inlagda': 'pickled',
    'pickled': 'pickled',
    // Distinct product colours (yellow/gul omitted so "lök"/"gul lök"/"yellow onion" match)
    'röd': 'red',
    'röda': 'red',
    'rött': 'red',
    'rödlök': 'red',
    'rödlökar': 'red',
    'red': 'red',
    'grön': 'green',
    'gröna': 'green',
    'grönt': 'green',
    'green': 'green',
    'svart': 'black',
    'svarta': 'black',
    'black': 'black',
    'vit': 'white',
    'vita': 'white',
    'vitt': 'white',
    'white': 'white',
  };

  /// Picks the first specific aisle across merged Swedish/English display
  /// names so an English-first merged row still lands in the right aisle.
  static String _bestAisle(_Accumulator acc) {
    final primary = ShoppingAisle.of(acc.displayName);
    if (primary != ShoppingCategory.other) return primary;
    for (final name in acc.allDisplayNames) {
      final aisle = ShoppingAisle.of(name);
      if (aisle != ShoppingCategory.other) return aisle;
    }
    return primary;
  }

  /// BUT-2304: third pass. Rows left sharing a group key (their units are not
  /// convertible) fold into the first-seen row; the first row with an amount
  /// is primary, later amount-bearing rows become extra amounts. Amount-less
  /// rows add nothing visible beyond their source count.
  static List<_Accumulator> _foldByName(Iterable<_Accumulator> rows) {
    final byName = <String, List<_Accumulator>>{};
    for (final row in rows) {
      byName.putIfAbsent(row.groupKey, () => []).add(row);
    }
    return [
      for (final group in byName.values)
        if (group.length == 1) group.first else _foldGroup(group),
    ];
  }

  static _Accumulator _foldGroup(List<_Accumulator> unordered) {
    // Pass 2 emits unjoinable rows before joined ones; restore first-seen
    // order so the display name and primary amount are deterministic.
    final group = [...unordered]..sort((a, b) => a.order.compareTo(b.order));
    final withAmount = group.where((r) => r.hasAmount).toList();
    final primary = withAmount.isEmpty ? group.first : withAmount.first;
    return _Accumulator(
        displayName: group.first.displayName,
        nameKey: primary.nameKey,
        unit: primary.unit,
        order: group.first.order,
      )
      ..groupKey = primary.groupKey
      ..sum = primary.sum
      ..hasAmount = primary.hasAmount
      ..sourceCount = group.fold(0, (n, r) => n + r.sourceCount)
      ..placements.addAll(group.expand((r) => r.placements))
      ..origins.addAll(group.map((r) => r.origins))
      ..ingredientIds.addAll(group.expand((r) => r.ingredientIds))
      ..allDisplayNames.addAll(group.expand((r) => r.allDisplayNames))
      ..extraAmounts = [
        for (final r in withAmount.skip(1)) (amount: r.sum, unit: r.unit),
      ];
  }

  /// BUT-1278: second pass that collapses same-name lines whose units share a
  /// measurement family (dl+ml, g+kg) into one line, summed in the family base
  /// unit and re-displayed in the most readable Swedish unit.
  ///
  /// Lines that can't be reduced to a canonical base (unit-less counts like
  /// "st", amount-less lines, unknown units) pass through untouched — they
  /// already merged exactly-by-unit-string in the first pass.
  static Iterable<_Accumulator> _mergeCompatibleUnits(
    Iterable<_Accumulator> accumulators,
    _ConversionCount converted,
  ) {
    // Keyed by "<nameKey>|<baseUnit>" — only entries with a usable amount AND
    // a recognized family unit are candidates; everything else stays as-is.
    final byBase = <String, _MergeGroup>{};
    final passthrough = <_Accumulator>[];

    for (final acc in accumulators) {
      final canonical = acc.hasAmount
          ? SmartUnitConverter.toCanonicalBase(acc.sum, acc.unit)
          : null;
      if (canonical == null) {
        passthrough.add(acc);
        continue;
      }
      final group = byBase.putIfAbsent(
        '${acc.groupKey}|${canonical.baseUnit}',
        () => _MergeGroup(firstSeen: acc, baseUnit: canonical.baseUnit),
      );
      // BUT-2067: pass 2 needs its own guard, because `toCanonicalBase`
      // MULTIPLIES on the way to the base unit (x100 for dl, x1000 for l and
      // kg). A total that pass 1 passed as finite can overflow right here, and
      // this route needs ONE row rather than two — `RecipeIngredient` parses
      // its amount with a bare `num.tryParse`, so an imported or OCR-read line
      // carries any magnitude it likes into the conversion.
      group.baseQuantity = QuantityParser.finiteQuantityOr1(
        group.baseQuantity + canonical.quantity,
        'menu_shopping_aggregator unit merge',
      );
      group.sourceCount += acc.sourceCount;
      group.placements.addAll(acc.placements);
      group.origins.add(acc.origins);
      group.memberUnits.add(acc.unit);
      group.ingredientIds.addAll(acc.ingredientIds);
      group.allDisplayNames.addAll(acc.allDisplayNames);
    }

    final result = <_Accumulator>[...passthrough];
    for (final group in byBase.values) {
      final joined = group.toAccumulator();
      // P6-U02: a row counts as converted when it was joined with another
      // row and now reads in a unit other than its own ("2 dl + 100 ml blir
      // 3 dl": the 100 ml row is converted).
      if (group.memberUnits.length > 1) {
        converted.value += group.memberUnits
            .where((unit) => unit != joined.unit)
            .length;
      }
      result.add(joined);
    }
    return result;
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
