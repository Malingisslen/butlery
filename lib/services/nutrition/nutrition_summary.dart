import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

enum NutritionLineStatus {
  counted,

  /// Counted from a usual amount, or one the household entered.
  estimated,

  /// A line the recipe marks as optional, or a spice too small to matter:
  /// left out of both the total and the "x av y" count, and not shown.
  skipped,

  /// The recipe states no amount ("salt", "persilja till garnering") or only
  /// a pinch: listed under "Ingår inte", never counted as missing.
  notIncluded,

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

  /// The food is the nearest relative of a name the table does not know
  /// ([NutritionRelative]), so the line is an estimate whatever its amount.
  final bool relative;

  /// A [NutritionLineStatus.notIncluded] line for salt, herbs or an optional
  /// garnish: listed, but it never makes the recipe too empty to count.
  final bool minor;

  /// The line as the recipe writes it, for the "Ingår inte" list.
  final String text;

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
    this.relative = false,
    this.minor = false,
    this.text = '',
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

  /// Counted lines whose amount or food is an estimate.
  int get estimatedLines => lines
      .where(
        (l) =>
            l.status == NutritionLineStatus.estimated ||
            (l.isCounted && l.relative),
      )
      .length;

  int get countableLines => lines
      .where(
        (l) =>
            l.status != NutritionLineStatus.skipped &&
            l.status != NutritionLineStatus.notIncluded,
      )
      .length;

  List<NutritionLine> get notIncluded =>
      lines.where((l) => l.status == NutritionLineStatus.notIncluded).toList();

  /// More than [maxNotIncludedShare] of the recipe has no amount, so a figure
  /// would leave out too much of it. Salt, herbs and garnish do not count.
  bool get tooMuchNotIncluded {
    final out = notIncluded.where((l) => !l.minor).length;
    return out > 0 && out > maxNotIncludedShare * (countableLines + out);
  }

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

  static const double maxNotIncludedShare = 1 / 3;

  /// Whether the figure may be shown: at least [minCountedShare] of the lines
  /// counted, no uncounted line with a stated weight of
  /// [maxMissingWeightShare] or more of the counted weight, and not
  /// [tooMuchNotIncluded].
  bool get isReliable {
    final countable = countableLines;
    if (countable == 0 || tooMuchNotIncluded) return false;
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
