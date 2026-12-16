import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_amount.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_line_reader.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/utils/text/ingredient_normalizer.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/utils/text/unit_converter.dart';

enum NutritionLineStatus {
  counted,

  /// Counted from a usual amount, or one the household entered.
  estimated,

  /// Salt, pepper or herbs with no amount: left out of both the total and
  /// the "x av y" count.
  skipped,

  /// No food matched the name; the user can pick one.
  noMatch,

  /// A food matched but the amount could not be turned into grams.
  noAmount,
}

/// Where the amount of an [NutritionLineStatus.estimated] line came from.
enum NutritionAmountSource { usual, household, thisRecipe }

class NutritionLine {
  final String name;
  final String? storageKey;
  final NutritionFood? food;
  final double? grams;
  final NutritionLineStatus status;

  /// The food came from the household's own choice.
  final bool chosenByHousehold;

  /// The amount an estimated line was counted from, in [amountUnit].
  final double? amount;
  final String? amountUnit;
  final NutritionAmountSource? amountSource;

  /// Units the user can enter for this line: those that weigh out to grams
  /// for its food. Empty when no food matched.
  final List<String> enterableUnits;

  /// The weight in grams the recipe states for a line that could not be
  /// counted ("350 g krusbär"); null when it states none or states it in
  /// pieces or volume, which cannot be weighed without a food.
  final double? statedGrams;

  /// A line the recipe marks as optional ("till pensling"): never counted
  /// and kept apart from salt and pepper in the measurement.
  final bool optional;

  const NutritionLine({
    required this.name,
    required this.storageKey,
    required this.status,
    this.food,
    this.grams,
    this.chosenByHousehold = false,
    this.amount,
    this.amountUnit,
    this.amountSource,
    this.enterableUnits = const [],
    this.optional = false,
    this.statedGrams,
  });

  bool get isCounted =>
      status == NutritionLineStatus.counted ||
      status == NutritionLineStatus.estimated;
}

class NutritionSummary {
  /// The whole recipe as written, at [basePortions].
  final NutrientValues total;
  final int? basePortions;
  final List<NutritionLine> lines;

  const NutritionSummary({
    required this.total,
    required this.basePortions,
    required this.lines,
  });

  int get countedLines => lines.where((l) => l.isCounted).length;

  int get estimatedLines =>
      lines.where((l) => l.status == NutritionLineStatus.estimated).length;

  int get countableLines =>
      lines.where((l) => l.status != NutritionLineStatus.skipped).length;

  List<NutritionLine> get missing => lines
      .where(
        (l) =>
            l.status == NutritionLineStatus.noMatch ||
            l.status == NutritionLineStatus.noAmount,
      )
      .toList();

  /// Share of the countable lines that are counted, below which no figure is
  /// shown.
  static const double minCountedShare = 0.8;

  /// A missing line this heavy, against the weight counted, makes the figure
  /// too low to show.
  static const double maxMissingWeightShare = 0.15;

  /// Whether the figure may be shown: at least [minCountedShare] of the lines
  /// counted and no uncounted line with a stated weight of
  /// [maxMissingWeightShare] or more of the counted weight.
  bool get isReliable {
    final countable = countableLines;
    if (countable == 0) return false;
    if (countedLines / countable < minCountedShare) return false;
    final countedWeight = lines
        .where((l) => l.isCounted)
        .fold<double>(0, (sum, l) => sum + (l.grams ?? 0));
    for (final line in missing) {
      final stated = line.statedGrams;
      if (stated != null && stated >= maxMissingWeightShare * countedWeight) {
        return false;
      }
    }
    return true;
  }

  /// Null when the recipe states no portion count.
  NutrientValues? get perPortion {
    final base = basePortions;
    if (base == null || base <= 0) return null;
    return total.scale(1 / base);
  }

  /// The whole recipe scaled to [portions]; the stated total when the recipe
  /// has no portion count to scale from.
  NutrientValues forPortions(int portions) =>
      perPortion?.scale(portions.toDouble()) ?? total;
}

/// Computes a recipe's nutrition from its ingredient lines. Deterministic:
/// it never guesses a food.
class NutritionCalculator {
  final NutritionTable table;

  /// The household's own picks: storage key → food id.
  final Map<String, int> householdChoices;

  /// The household's own amounts: an ingredient key (every recipe, per four
  /// portions) or a recipe key (that recipe, as entered).
  final Map<String, NutritionAmountChoice> amountChoices;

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
        final line = _readLine(read, recipeId, scale);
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
    String? recipeId,
    double scale,
  ) {
    final first = _line(read.alternatives.first, recipeId, scale);
    if (read.optional) {
      return NutritionLine(
        name: first.name,
        storageKey: first.storageKey,
        status: NutritionLineStatus.skipped,
        optional: true,
      );
    }
    if (first.isCounted) return first;
    for (final alt in read.alternatives.skip(1)) {
      final line = _line(alt, recipeId, scale);
      if (line.isCounted) return line;
    }
    return first;
  }

  NutritionLine _line(RecipeIngredient entry, String? recipeId, double scale) {
    final name = entry.name.trim().isEmpty ? entry.raw.trim() : entry.name;
    final stated = _statedGrams(entry);
    final storageKey = NutritionKey.storageKey(name);
    final candidates = _candidates(name);
    final curated = _firstOrNull(candidates.map(table.curated));
    final chosenId = storageKey == null ? null : householdChoices[storageKey];
    final chosenFood = chosenId == null ? null : table.food(chosenId);
    final food =
        chosenFood ?? (curated == null ? null : table.food(curated.foodId));

    if (food == null && candidates.any(table.isNegligible)) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.skipped,
      );
    }
    if (food == null) {
      return NutritionLine(
        name: name,
        storageKey: storageKey,
        status: NutritionLineStatus.noMatch,
        statedGrams: stated,
      );
    }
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
      );
    }
    return NutritionLine(
      name: name,
      storageKey: storageKey,
      food: food,
      chosenByHousehold: chosenFood != null,
      enterableUnits: enterable,
      status: amount == null && weights.toTaste
          ? NutritionLineStatus.skipped
          : NutritionLineStatus.noAmount,
      statedGrams: stated,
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

  static final _liquidOrContainer = RegExp(r'\s+(?:i|på)\s+');
  static final _description = RegExp(r'\s*[,(]');

  static T? _firstOrNull<T>(Iterable<T?> values) {
    for (final v in values) {
      if (v != null) return v;
    }
    return null;
  }
}
