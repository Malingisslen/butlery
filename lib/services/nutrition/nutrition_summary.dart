import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_line_state.dart';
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

  /// The amount an estimated line was counted from, in [amountUnit]; on a
  /// line that could not be counted, the amount the recipe states.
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

  /// The share of the stated weight counted as eaten, for a line whose
  /// weight includes bone or shell; null when all of it is. Shown as an
  /// estimate, like [relative].
  final double? edibleShare;

  /// A line of a brine whose food is the recipe itself (a pickle, not a
  /// pickled side): the food's share of the brine cannot be told, so the
  /// recipe hides its figure ([NutritionSummary.hasBrine]).
  final bool wholeBrine;

  /// Salt, herbs or an optional garnish: listed under "Ingår inte" without
  /// making the recipe too empty to count, and, left uncounted, never heavy
  /// enough to hide the figure.
  final bool minor;

  /// The line as the recipe writes it, for the "Ingår inte" list.
  final String text;

  /// Counted from the table's standard serving, scaled by the user's portion
  /// size, so changing that size changes this line.
  final bool portionSized;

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
    this.edibleShare,
    this.wholeBrine = false,
    this.minor = false,
    this.text = '',
    this.portionSized = false,
  });

  NutritionLine asWholeBrine() => _copy(wholeBrine: true);

  /// The same line under the name the recipe gives it.
  NutritionLine named(String name) => _copy(name: name);

  NutritionLine _copy({String? name, bool? wholeBrine}) => NutritionLine(
    name: name ?? this.name,
    storageKey: storageKey,
    status: status,
    food: food,
    grams: grams,
    chosenByHousehold: chosenByHousehold,
    amount: amount,
    amountUnit: amountUnit,
    amountSource: amountSource,
    enterableUnits: enterableUnits,
    optional: optional,
    statedGrams: statedGrams,
    relative: relative,
    edibleShare: edibleShare,
    wholeBrine: wholeBrine ?? this.wholeBrine,
    minor: minor,
    text: text,
    portionSized: portionSized,
  );

  bool get isCounted =>
      status == NutritionLineStatus.counted ||
      status == NutritionLineStatus.estimated;

  /// Counted from a food or a weight that is itself an estimate: the nearest
  /// relative, or the edible part of a weight with bone or shell.
  bool get isEstimatedFood => relative || edibleShare != null;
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

  /// At least one counted line follows the user's portion size.
  bool get hasPortionSizedLines => lines.any(
    (l) => l.portionSized && l.status == NutritionLineStatus.estimated,
  );

  /// Counted lines whose amount or food is an estimate.
  int get estimatedLines => lines
      .where(
        (l) =>
            l.status == NutritionLineStatus.estimated ||
            (l.isCounted && l.isEstimatedFood),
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

  /// Units small enough that a line left uncounted in them cannot move the
  /// figure much; any other unit may hide a heavy food (Malin 16 Dec: hide
  /// the figure when the missing food can weigh heavily).
  static const Set<String> smallUnits = {
    'krm',
    'tsk',
    'nypa',
    'nypor',
    'aning',
    'kvist',
    'kvistar',
    'blad',
    'droppe',
    'droppar',
    'stänk',
    // A stock cube: about 10 g and 30 kcal.
    'tärning',
    'tärningar',
  };

  /// How much of a known food a line without an amount is taken to hold at
  /// most, when asking whether it could weigh heavily in energy.
  static const double assumedMissingGrams = 500;

  /// Up to this many tablespoons is still a small amount.
  static const double maxSmallTablespoons = 1;

  /// A figure above this per portion is more likely a misread line (a litre
  /// of frying oil, a whole bag counted as eaten) than a real dish, so it is
  /// not shown.
  static const double maxKcalPerPortion = 1600;

  /// Below this per portion a figure is shown only when every line counted:
  /// a broth or a pickle can really be this light, but a left-out food would
  /// look the same (Malin 19 Dec).
  static const double minKcalPerPortionWithGaps = 40;

  static const double maxNotIncludedShare = 1 / 3;

  /// Whether the figure may be shown: at least [minCountedShare] of the lines
  /// counted, every uncounted line light ([_isLight]), not
  /// [tooMuchNotIncluded], [soaksUpFat] or [hasBrine], and per portion at
  /// most [maxKcalPerPortion].
  bool get isReliable {
    final countable = countableLines;
    if (countable == 0 || tooMuchNotIncluded) return false;
    if (countedLines / countable < minCountedShare) return false;
    final countedWeight = lines
        .where((l) => l.isCounted)
        .fold<double>(0, (sum, l) => sum + (l.grams ?? 0));
    if (!missing.every((l) => _isLight(l, countedWeight, total.kcal))) {
      return false;
    }
    if (soaksUpFat || hasBrine) return false;
    final kcal = perPortion?.kcal;
    if (kcal != null &&
        kcal < minKcalPerPortionWithGaps &&
        missing.isNotEmpty) {
      return false;
    }
    return kcal == null || kcal <= maxKcalPerPortion;
  }

  /// Why no figure is shown; null when one is.
  NutritionHiddenReason? get hiddenReason {
    if (isReliable) return null;
    if (soaksUpFat) return NutritionHiddenReason.deepFried;
    if (hasBrine) return NutritionHiddenReason.brine;
    final kcal = perPortion?.kcal;
    if (kcal != null && kcal > maxKcalPerPortion) {
      return NutritionHiddenReason.implausible;
    }
    return NutritionHiddenReason.missing;
  }

  /// Deep-fried: the fat the food soaks up is left out and can be a fifth
  /// of the dish (Malin 16 Dec: hide the figure when a left-out food can
  /// weigh heavily).
  bool get soaksUpFat => notIncluded.any(
    (l) => NutritionLineState.isDeepFrying(l.text.isEmpty ? l.name : l.text),
  );

  /// Pickled in a brine: most of the brine's sugar stays in the jar, a share
  /// the recipe cannot say, so a figure counting all of it is far too high.
  /// [NutritionBaths] marks a brine whose food is the whole recipe; a lot of
  /// spirit vinegar it did not read as a brine hides the figure too.
  bool get hasBrine => lines.any(
    (l) =>
        l.wholeBrine ||
        l.isCounted &&
            l.edibleShare == null &&
            l.food != null &&
            _vinegar.hasMatch(l.food!.name) &&
            (l.grams ?? 0) >= minBrineGrams,
  );

  // Spirit vinegar is what a brine is made of; wine and balsamic vinegar go
  // into sauces, chutneys and marinades that are eaten.
  static final _vinegar = RegExp(
    r'^ättiksprit',
    caseSensitive: false,
  );

  /// Vinegar from this weight up is a brine, not a dash for taste.
  static const double minBrineGrams = 40;

  /// An uncounted line that cannot weigh much: a spice, a small unit, or a
  /// stated weight under [maxMissingWeightShare] of the counted weight. A
  /// line in decilitres, pieces or packs of an unknown food can be the bulk
  /// of the dish.
  static bool _isLight(
    NutritionLine line,
    double countedWeight,
    double countedKcal,
  ) {
    if (line.minor) return true;
    final stated = line.statedGrams;
    if (stated != null) return stated < maxMissingWeightShare * countedWeight;
    // A known food too thin in energy to matter even at a generous amount:
    // a head of cabbage, a few tomatoes, water.
    final food = line.food;
    if (food != null &&
        food.per100g.kcal * assumedMissingGrams / 100 <
            maxMissingWeightShare * countedKcal) {
      return true;
    }
    final unit = line.amountUnit?.trim().toLowerCase();
    if (unit == null) return false;
    if (smallUnits.contains(unit)) return true;
    return unit == 'msk' && (line.amount ?? 0) <= maxSmallTablespoons;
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

/// Why the sheet shows no figure.
enum NutritionHiddenReason {
  /// Too much of the recipe is uncounted; the user can fill it in.
  missing,

  /// The fat a deep-fried food soaks up is not known.
  deepFried,

  /// Most of a pickling brine is not eaten.
  brine,

  /// The figure per portion is too high to be a real dish.
  implausible,
}
