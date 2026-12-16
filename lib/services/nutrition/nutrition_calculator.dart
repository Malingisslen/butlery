import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_amount.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:butlery/services/nutrition/nutrition_relative.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/utils/text/unit_converter.dart';

export 'package:butlery/services/nutrition/nutrition_summary.dart';

/// Computes a recipe's nutrition from its ingredient lines. Deterministic.
class NutritionCalculator {
  final NutritionTable table;

  /// The household's own picks: storage key → food id.
  final Map<String, int> householdChoices;

  /// The household's own amounts: an ingredient key (every recipe, per four
  /// portions) or a recipe key (that recipe, as entered).
  final Map<String, NutritionAmountChoice> amountChoices;

  /// Amounts too small to count that say no more than "a little" (Malin
  /// 2026-12-16); "en skvätt" stays something the household can fill in.
  static const pinchUnits = {'nypa', 'nypor', 'aning'};

  /// The portions the curated usual amounts and an all-recipes amount are
  /// written for.
  static const int referencePortions = 4;

  const NutritionCalculator({
    required this.table,
    this.householdChoices = const {},
    this.amountChoices = const {},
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
    var total = NutrientValues.zero;
    final lines = <NutritionLine>[];
    final scale =
        (portions == null || portions <= 0 ? referencePortions : portions) /
        referencePortions;
    for (final entry in ingredients) {
      final reads = readLines
          ? NutritionLineReader.read(entry)
          : [
              NutritionReadLine([_legacyStructured(entry)]),
            ];
      for (final read in reads) {
        final line = _readLine(read, entry.raw, recipeId, scale, relatives);
        if (line.isCounted) {
          total += line.food!.per100g.scale(line.grams! / 100);
        }
        lines.add(line);
      }
    }
    return NutritionSummary(
      total: total,
      basePortions: portions,
      lines: lines,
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
    bool relatives,
  ) {
    final text = raw.trim();
    final first = _line(
      read.alternatives.first,
      text,
      recipeId,
      scale,
      relatives,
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
    RecipeIngredient entry,
    String text,
    String? recipeId,
    double scale,
    bool relatives,
  ) {
    final name = entry.name.trim().isEmpty ? entry.raw.trim() : entry.name;
    final stated = _statedGrams(entry);
    final storageKey = NutritionKey.storageKey(name);
    final candidates = _candidates(name);
    var curated = _firstOrNull(candidates.map(table.curated));
    final chosenId = storageKey == null ? null : householdChoices[storageKey];
    final chosenFood = chosenId == null ? null : table.food(chosenId);

    if (chosenFood == null &&
        curated == null &&
        candidates.any(table.isNegligible)) {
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
    final food =
        chosenFood ?? (curated == null ? null : table.food(curated.foodId));
    final pinch =
        entry.amount != null &&
        pinchUnits.contains(entry.unit?.trim().toLowerCase());
    if (food == null) {
      if (entry.amount == null || pinch) {
        return NutritionLine(
          name: name,
          storageKey: storageKey,
          status: NutritionLineStatus.notIncluded,
          text: text,
        );
      }
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.noMatch,
        statedGrams: stated,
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
            unit: entry.unit,
            match: weights,
          );
    if (ownGrams != null) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        food: food,
        grams: ownGrams,
        chosenByHousehold: chosenFood != null,
        status: NutritionLineStatus.counted,
        enterableUnits: enterable,
        relative: isRelative,
      );
    }
    // A stated amount the table cannot weigh ("1 nypa") is the recipe's own
    // word, so only the household's amount may replace it, not a usual one.
    final estimate = _estimate(
      storageKey,
      recipeId,
      scale,
      weights,
      allowUsual: amount == null,
    );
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
        minor: weights.toTaste,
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
      relative: isRelative,
    );
  }

  static double? _statedGrams(RecipeIngredient entry) {
    final amount = entry.amount;
    final unit = entry.unit;
    if (amount == null || unit == null) return null;
    final measure = SmartUnitConverter.toCanonicalBase(amount.toDouble(), unit);
    return measure != null && measure.baseUnit == 'g' ? measure.quantity : null;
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
        scale,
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

  /// Names to look [name] up under, most specific first: as written, then
  /// normalised ("hackad gul lök" → "gul lök"), each also with leading words
  /// dropped ("färsk koriander" → "koriander").
  List<String> _candidates(String name) {
    // "musslor i vatten": the food is what comes before "i" or "på". The whole
    // name is still tried first as written, since "tonfisk i olja" and
    // "kikärtor på burk" have rows of their own.
    final whole = NutritionKey.lookupKey(name);
    final key = NutritionKey.lookupKey(name.split(_liquidOrContainer).first);
    if (key.isEmpty) return const [];
    // "valnötter, grovt hackade": after a comma or "(" the line usually
    // describes the food, so the part before it is tried too. It comes last
    // because "stor, mjölig potatis" puts the food after the comma.
    final head = NutritionKey.lookupKey(
      name
          .split(_description)
          .firstWhere((p) => p.trim().isNotEmpty, orElse: () => '')
          .split(_liquidOrContainer)
          .first,
    );
    return [
      if (whole.isNotEmpty && whole != key) whole,
      for (final candidate in {key, _normalized(key), head, _normalized(head)})
        if (candidate.isNotEmpty)
          for (final words in [candidate.split(' ')])
            for (var i = 0; i < words.length; i++) words.sublist(i).join(' '),
    ];
  }

  static String _normalized(String key) => key.isEmpty
      ? ''
      : NutritionKey.lookupKey(IngredientNormalizer.normalize(key).normalized);

  static final _digit = RegExp(r'\d');
  static final _liquidOrContainer = RegExp(r'\s+(?:i|på)\s+');
  static final _description = RegExp(r'\s*[,(]');

  static T? _firstOrNull<T>(Iterable<T?> values) {
    for (final v in values) {
      if (v != null) return v;
    }
    return null;
  }
}
