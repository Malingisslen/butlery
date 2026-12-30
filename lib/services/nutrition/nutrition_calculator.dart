import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_amount.dart';
import 'package:butlery/services/nutrition/nutrition_baths.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:butlery/services/nutrition/nutrition_line_state.dart';
import 'package:butlery/services/nutrition/nutrition_meaning.dart';
import 'package:butlery/services/nutrition/nutrition_name_candidates.dart';
import 'package:butlery/services/nutrition/nutrition_own_parts.dart';
import 'package:butlery/services/nutrition/nutrition_relative.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

export 'package:butlery/services/nutrition/nutrition_summary.dart';

/// Computes a recipe's nutrition from its ingredient lines. Deterministic.
class NutritionCalculator {
  final NutritionTable table;

  /// The household's own picks: storage key → food id.
  final Map<String, int> householdChoices;

  /// The household's own amounts: an ingredient key (every recipe, per four
  /// portions) or a recipe key (that recipe, as entered).
  final Map<String, NutritionAmountChoice> amountChoices;

  /// What the household says the ingredients are that the app does not know
  /// ("sambal badjak" → sojasås), by line key.
  final Map<String, IngredientData> meanings;

  /// The user's portion size: scales only a standard serving guessed for a
  /// line without a weight, never an amount the recipe or household gives.
  final PortionSize portionSize;

  /// Amounts too small to count that say no more than "a little" (Malin
  /// 2026-12-16); "en skvätt" stays something the household can fill in.
  static const pinchUnits = {
    'nypa',
    'nypor',
    'aning',
    'pinch',
    'pinches',
    'dash',
  };

  /// The portions the curated usual amounts and an all-recipes amount are
  /// written for.
  static const int referencePortions = 4;

  const NutritionCalculator({
    required this.table,
    this.householdChoices = const {},
    this.amountChoices = const {},
    this.meanings = const {},
    this.portionSize = PortionSize.normal,
  });

  NutritionSummary calculate({
    required List<RecipeIngredient> ingredients,
    required int? portions,
    String? recipeId,

    /// False keeps exactly one line per ingredient, in order, for a caller
    /// that indexes the lines by ingredient (the allergen weigher); the reader
    /// may turn one ingredient into several lines.
    bool readLines = true,

    /// False keeps a name the table does not know uncounted instead of
    /// counting it as its nearest relative; the allergen weigher passes false
    /// so an estimate never weighs an allergen.
    bool relatives = true,
  }) {
    final lines = <NutritionLine>[];
    final sections = <String?>[];
    final scale =
        (portions == null || portions <= 0 ? referencePortions : portions) /
        referencePortions;
    for (var i = 0; i < ingredients.length; i++) {
      final entry = ingredients[i];
      if (NutritionOwnParts.refersTo(ingredients, i) ||
          NutritionOwnParts.labelsNext(ingredients, i)) {
        lines.add(
          NutritionLine(
            name: entry.name.trim().isEmpty ? entry.raw.trim() : entry.name,
            storageKey: NutritionKey.storageKey(entry.name),
            status: NutritionLineStatus.notIncluded,
            minor: true,
            text: entry.raw.trim(),
          ),
        );
        sections.add(entry.section);
        continue;
      }
      final reads = readLines
          ? NutritionLineReader.read(entry)
          : [
              NutritionReadLine([_legacyStructured(entry)]),
            ];
      final served = NutritionLineState.isServed(entry.section, entry.raw);
      for (final read in reads) {
        NutritionLine lineOf(NutritionReadLine read, String raw) =>
            _readLine(read, raw, recipeId, scale, relatives, served: served);
        lines.add(
          NutritionMeaning.fill(lineOf(read, entry.raw), entry, meanings, (as) {
            return lineOf(NutritionLineReader.read(as).first, as.raw);
          }),
        );
        sections.add(entry.section);
      }
    }
    // The allergen weigher passes relatives: false and must not weigh a food
    // from an estimated bath.
    final adjusted = relatives
        ? NutritionBaths.apply(lines, sections, table)
        : lines;
    var total = NutrientValues.zero;
    for (final line in adjusted) {
      if (line.isCounted) {
        total += line.food!.eaten.scale(line.grams! / 100);
      }
    }
    return NutritionSummary(
      total: total,
      basePortions: portions,
      lines: adjusted,
    );
  }

  // A line with no parsed amount yet is derived the way the recipe form does.
  RecipeIngredient _legacyStructured(RecipeIngredient entry) =>
      entry.amount == null && entry.unit == null
      ? StructuredIngredientDeriver.derive(entry.raw)
      : entry;

  /// The first alternative that counts; when none does, the first one, which
  /// is the one the user sees and can fill in.
  NutritionLine _readLine(
    NutritionReadLine read,
    String raw,
    String? recipeId,
    double scale,
    bool relatives, {
    bool served = false,
  }) {
    final text = raw.trim();
    final first = _line(
      read.alternatives.first,
      text,
      recipeId,
      scale,
      relatives,
      served: served,
    );
    if (read.optional) {
      // A garnish the recipe gives no amount is listed under "Ingår inte";
      // an optional line with an amount ("1 msk smör till pensling") or an
      // alternative ("eller margarin") is left out silently, as before.
      // A digit means the recipe does give an amount, even where the reader
      // could not take it apart ("eventuellt 1 msk socker").
      final listed =
          read.garnish &&
          first.status != NutritionLineStatus.skipped &&
          read.alternatives.first.amount == null &&
          !_digit.hasMatch(text);
      return NutritionLine(
        name: first.name,
        storageKey: first.storageKey,
        status: listed
            ? NutritionLineStatus.notIncluded
            : NutritionLineStatus.skipped,
        optional: true,
        minor: listed,
        text: text,
      );
    }
    if (first.isCounted) return first;
    for (final alt in read.alternatives.skip(1)) {
      final line = _line(alt, text, recipeId, scale, relatives);
      if (line.isCounted) return line;
    }
    return first;
  }

  NutritionLine _line(
    RecipeIngredient given,
    String text,
    String? recipeId,
    double scale,
    bool relatives, {
    bool served = false,
  }) {
    // "1 svampbuljongtärningar": the cube is the unit, whatever its flavour.
    final entry =
        _cube.hasMatch(NutritionKey.lookupKey(given.name)) &&
            given.amount != null &&
            _isPieces(given.unit)
        ? RecipeIngredient(
            name: 'buljongtärning',
            raw: given.raw,
            amount: given.amount,
            unit: 'tärning',
          )
        : given;
    final name = entry.name.trim().isEmpty ? entry.raw.trim() : entry.name;
    // A line split into foods ("1 hel kyckling, 2 dl buljong") gives each
    // part its own words: one part's state is not another's.
    final own = entry.raw.trim().isEmpty ? text : entry.raw.trim();
    final stated = NutritionAmount.statedGrams(entry.amount, entry.unit);
    final storageKey = NutritionKey.storageKey(name);
    // A row to serve with and no amount is listed, but is no gap in the dish.
    final atTable = served && entry.amount == null && !_digit.hasMatch(own);
    if (NutritionLineState.isPouredAway(own)) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.notIncluded,
        minor: true,
        text: text,
      );
    }
    // The line's state goes in front of the name first ("kokt ris"), so a
    // table row for the food in that state wins over the plain food.
    // "2 förp kikärtor": a package of a food sold canned is a can, so the
    // canned row and its drained weight count, not the dry food.
    final package = _isPackage(entry.unit);
    final canned = NutritionNameCandidates.cannedRows(
      name,
      package,
      table.curated,
    );
    final candidates = [
      ...canned,
      for (final word in NutritionLineState.prefixes(own))
        for (final base in NutritionNameCandidates.of(name)) '$word $base',
      ...NutritionNameCandidates.of(name),
    ];
    final firstCurated = candidates.indexWhere((c) => table.curated(c) != null);
    final firstNegligible = candidates.indexWhere(table.isNegligible);
    var curated = firstCurated < 0
        ? null
        : table.curated(candidates[firstCurated]);
    if (curated != null && firstCurated > canned.length) {
      curated = NutritionAmount.sameFoodThatWeighs(
        curated,
        entry.unit,
        candidates.skip(firstCurated + 1).map(table.curated),
      );
    }
    final chosenId = storageKey == null ? null : householdChoices[storageKey];
    final chosenFood = chosenId == null ? null : table.food(chosenId);
    // "torkad basilika" is negligible even though "basilika" has a row.
    if (chosenFood == null &&
        firstNegligible >= 0 &&
        (firstCurated < 0 || firstNegligible < firstCurated)) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.skipped,
      );
    }
    // The household's pick wins over a relative, which only fills a gap.
    final relative = chosenFood == null && curated == null && relatives
        ? NutritionRelative.find(table, candidates)
        : null;
    curated ??= relative?.match;
    var food =
        chosenFood ?? (curated == null ? null : table.food(curated.foodId));
    // The household's own pick is taken as meant; the table's match is not
    // when the line names another state ("kokt ris" against dry rice).
    if (chosenFood == null &&
        food != null &&
        !(firstCurated >= 0 && firstCurated < canned.length) &&
        !NutritionLineState.isChoice(text) &&
        NutritionLineState.conflicts(own, food.name)) {
      food = null;
      curated = null;
    }
    final pinch =
        entry.amount != null &&
        pinchUnits.contains(entry.unit?.trim().toLowerCase());
    if (food == null) {
      if (entry.amount == null || pinch) {
        return NutritionLine(
          name: name,
          storageKey: storageKey,
          status: NutritionLineStatus.notIncluded,
          minor: atTable,
          text: text,
        );
      }
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.noMatch,
        statedGrams: stated,
        amount: entry.amount?.toDouble(),
        amountUnit: entry.unit,
      );
    }
    final isRelative = chosenFood == null && relative != null;
    final weights = curated ?? IngredientMatch(foodId: food.id);
    final enterable = _enterableUnits(weights);
    final amount = entry.amount;
    final ownGrams = amount == null
        ? null
        : NutritionAmount.grams(
            amount: amount,
            unit: package && firstCurated >= 0 && firstCurated < canned.length
                ? 'burk'
                : _clove.hasMatch(name) && _isPieces(entry.unit)
                ? 'klyfta'
                : entry.unit,
            match: weights,
          );
    final size = stated == null && _isPieces(entry.unit)
        ? NutritionLineState.pieceSize(own, food.name)
        : 1.0;
    // "6 port pizzadeg": the grams come from the table's usual serving, so the
    // line is an estimate the household may still replace. It is shown in
    // grams because the amount sheet offers weights and volumes.
    final serving = ownGrams != null && NutritionAmount.isServing(entry.unit);
    if (ownGrams != null && !serving) {
      final edible = NutritionLineState.edibleShare(
        own,
        food.name,
        weighed: stated != null,
      );
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        food: food,
        grams: ownGrams * size * (edible ?? 1),
        edibleShare: edible,
        chosenByHousehold: chosenFood != null,
        status: NutritionLineStatus.counted,
        enterableUnits: enterable,
        relative: isRelative,
      );
    }
    // A stated amount the table cannot weigh ("1 nypa") is the recipe's own
    // word, so only the household's amount may replace it, not a usual one.
    final estimate =
        _estimate(
          storageKey,
          recipeId,
          scale,
          weights,
          allowUsual: amount == null,
        ) ??
        (serving
            ? (
                grams: ownGrams * portionSize.factor,
                amount: ownGrams * portionSize.factor,
                unit: 'g',
                source: NutritionAmountSource.usual,
              )
            : null);
    if (estimate != null) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        food: food,
        grams: estimate.grams,
        chosenByHousehold: chosenFood != null,
        status: NutritionLineStatus.estimated,
        amount: estimate.amount,
        amountUnit: estimate.unit,
        amountSource: estimate.source,
        enterableUnits: enterable,
        relative: isRelative,
        portionSized:
            estimate.source == NutritionAmountSource.usual &&
            (serving || NutritionAmount.isServingSizedUsual(weights)),
      );
    }
    if (amount == null || pinch) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        food: food,
        chosenByHousehold: chosenFood != null,
        enterableUnits: enterable,
        status: NutritionLineStatus.notIncluded,
        minor: weights.toTaste || atTable,
        text: text,
      );
    }
    return NutritionLine(
      name: name,
      storageKey: storageKey,
      food: food,
      chosenByHousehold: chosenFood != null,
      enterableUnits: enterable,
      status: NutritionLineStatus.noAmount,
      statedGrams: stated,
      amount: amount.toDouble(),
      amountUnit: entry.unit ?? _leadingSmallUnit(name),
      relative: isRelative,
      minor: weights.toTaste,
    );
  }

  /// A small unit the parser left at the head of the name ("2 tärningar
  /// grönsaksbuljong"), so the line is still known to be light.
  static String? _leadingSmallUnit(String name) {
    final first = name.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return NutritionSummary.smallUnits.contains(first) ? first : null;
  }

  /// The amount to count a line with none of its own: the household's amount
  /// for this recipe, then its amount for every recipe, then the curated
  /// usual amount. Null when none of them weighs out.
  ({double grams, double amount, String unit, NutritionAmountSource source})?
  _estimate(
    String? storageKey,
    String? recipeId,
    double scale,
    IngredientMatch weights, {
    required bool allowUsual,
  }) {
    final recipeKey = storageKey == null || recipeId == null
        ? null
        : NutritionAmountChoice.recipeKey(recipeId, storageKey);
    final candidates = [
      (amountChoices[recipeKey], 1.0, NutritionAmountSource.thisRecipe),
      (amountChoices[storageKey], scale, NutritionAmountSource.household),
      (
        allowUsual ? weights.defaultAmount : null,
        NutritionAmount.isServingSizedUsual(weights)
            ? scale * portionSize.factor
            : scale,
        NutritionAmountSource.usual,
      ),
    ];
    for (final (choice, factor, source) in candidates) {
      if (choice == null) continue;
      final amount = choice.amount * factor;
      final grams = NutritionAmount.grams(
        amount: amount,
        unit: choice.unit,
        match: weights,
      );
      if (grams != null) {
        return (
          grams: grams,
          amount: amount,
          unit: choice.unit,
          source: source,
        );
      }
    }
    return null;
  }

  List<String> _enterableUnits(IngredientMatch weights) => [
    for (final unit in NutritionAmountChoice.allowedUnits)
      if (unit == 'g' ||
          unit == 'kg' ||
          (unit == 'st'
              ? weights.gramsPerUnit.containsKey('st')
              : weights.gramsPerDl != null))
        unit,
  ];

  /// The table entry a line named [name] is matched to, the same way
  /// [calculate] picks it before relatives and household choices; null when
  /// none is.
  String? tableKey(String name) {
    for (final candidate in NutritionNameCandidates.of(name)) {
      final key = table.curatedKey(candidate);
      if (key != null) return key;
    }
    return null;
  }

  static final _digit = RegExp(r'\d');

  // "5 vitlöksklyftor" / "2 garlic cloves" counts cloves, not heads, whichever
  // parser read it.
  static final _clove = RegExp(
    r'vitlöksklyft|garlic\s+cloves?',
    caseSensitive: false,
  );
  static final _cube = RegExp(
    r'^[\wåäö]+buljongtärning(ar)?$',
    caseSensitive: false,
  );

  static bool _isPackage(String? unit) {
    final u = unit?.trim().toLowerCase();
    return u != null &&
        (u == 'paket' ||
            u == 'pkt' ||
            u.startsWith('förp') ||
            u == 'package' ||
            u == 'packages' ||
            u == 'pkg' ||
            u == 'pack' ||
            u == 'packs' ||
            u == 'can' ||
            u == 'cans' ||
            u == 'tin' ||
            u == 'tins');
  }

  static bool _isPieces(String? unit) =>
      unit == null || unit.trim().isEmpty || unit.trim().toLowerCase() == 'st';
}
