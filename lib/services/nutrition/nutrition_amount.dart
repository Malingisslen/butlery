import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/utils/text/unit_converter.dart';

/// Converts a recipe line's amount and unit to grams of a matched ingredient.
class NutritionAmount {
  NutritionAmount._();

  /// Plural and long spellings of the piece-type units the curated table
  /// uses, folded to the table's spelling.
  static const Map<String, String> _pieceUnits = {
    'st': 'st',
    'st.': 'st',
    'styck': 'st',
    'stycken': 'st',
    'klyfta': 'klyfta',
    'klyftor': 'klyfta',
    'burk': 'burk',
    'burkar': 'burk',
    'paket': 'paket',
    'pkt': 'paket',
    'förp': 'paket',
    'förpackning': 'paket',
    'förpackningar': 'paket',
    'påse': 'påse',
    'påsar': 'påse',
    'knippe': 'knippe',
    'knippen': 'knippe',
    'kruka': 'kruka',
    'krukor': 'kruka',
    'skiva': 'skiva',
    'skivor': 'skiva',
    'bit': 'bit',
    'bitar': 'bit',
    'näve': 'näve',
    'nävar': 'näve',
    'tärning': 'tärning',
    'tärningar': 'tärning',
    'port': 'port',
    'port.': 'port',
    'portion': 'port',
    'portioner': 'port',
    // "bulgur till 4 personer": the recipe names how many it serves.
    'person': 'port',
    'personer': 'port',
    'pers': 'port',
    'pers.': 'port',
    // English piece/container units folded to the table's Swedish keys.
    'clove': 'klyfta',
    'cloves': 'klyfta',
    'can': 'burk',
    'cans': 'burk',
    'tin': 'burk',
    'tins': 'burk',
    'package': 'paket',
    'packages': 'paket',
    'pkg': 'paket',
    'pack': 'paket',
    'packs': 'paket',
    'packet': 'paket',
    'packets': 'paket',
    'bag': 'påse',
    'bags': 'påse',
    'bunch': 'knippe',
    'bunches': 'knippe',
    'pot': 'kruka',
    'pots': 'kruka',
    'slice': 'skiva',
    'slices': 'skiva',
    'piece': 'st',
    'pieces': 'st',
    'pc': 'st',
    'pcs': 'st',
    'handful': 'näve',
    'handfuls': 'näve',
    'cube': 'tärning',
    'cubes': 'tärning',
    'stalk': 'stjälk',
    'stalks': 'stjälk',
    'sprig': 'blad',
    'sprigs': 'blad',
    'leaf': 'blad',
    'leaves': 'blad',
    'head': 'huvud',
    'heads': 'huvud',
    'serving': 'port',
    'servings': 'port',
  };

  /// "4 port" and "till 4 personer" name servings, not a weight: the grams
  /// come from the table's usual serving of the food, so they are an estimate.
  static bool isServing(String? unit) =>
      _pieceUnits[unit.orEmpty().toLowerCase().trim()] == 'port';

  /// Grams for [amount] [unit] of [match], or null when it cannot be weighed
  /// without guessing: an unknown unit, a volume of something with no
  /// density, or a piece of something with no piece weight. A missing unit
  /// means pieces ("2 ägg").
  static double? grams({
    required num amount,
    required String? unit,
    required IngredientMatch match,
  }) {
    final u = unit.orEmpty().toLowerCase().trim();
    if (u.isEmpty) return _pieces(amount, 'st', match);

    final measure = SmartUnitConverter.toCanonicalBase(amount.toDouble(), u);
    if (measure != null) {
      if (measure.baseUnit == 'g') return measure.quantity;
      final perDl = match.gramsPerDl;
      return perDl == null ? null : measure.quantity / 100 * perDl;
    }

    final direct = match.gramsPerUnit[u];
    if (direct != null) return amount * direct;
    // US stick of butter/margarine = 1/2 cup (~113 g); celery stick = stjälk.
    if (u == 'stick' || u == 'sticks') {
      final stickGrams =
          match.gramsPerUnit['stick'] ?? match.gramsPerUnit['stjälk'];
      if (stickGrams != null) return amount * stickGrams;
      final perDl = match.gramsPerDl;
      return perDl == null ? null : amount * 1.185 * perDl;
    }
    final piece = _pieceUnits[u];
    return piece == null ? null : _pieces(amount, piece, match);
  }

  /// "4 port pasta (t ex farfalle)": the row of a trailing word can name the
  /// right food and still lack the line's unit, so the first of [later] for the
  /// same food that can weigh the unit takes over from [first].
  static IngredientMatch sameFoodThatWeighs(
    IngredientMatch first,
    String? unit,
    Iterable<IngredientMatch?> later,
  ) {
    if (_weighs(first, unit)) return first;
    for (final other in later) {
      if (other != null &&
          other.foodId == first.foodId &&
          _weighs(other, unit)) {
        return other;
      }
    }
    return first;
  }

  static bool _weighs(IngredientMatch match, String? unit) =>
      grams(amount: 1, unit: unit, match: match) != null;

  /// The weight in grams a line states ("350 g"), or null when it states it
  /// in pieces or volume, or not at all.
  static double? statedGrams(num? amount, String? unit) {
    if (amount == null || unit == null) return null;
    final measure = SmartUnitConverter.toCanonicalBase(amount.toDouble(), unit);
    return measure != null && measure.baseUnit == 'g' ? measure.quantity : null;
  }

  /// A usual amount counted in pieces or servings ("4 st" bread) is a meal's
  /// share of the food, so it follows the portion size; one in spoons is
  /// seasoning or frying fat, which a larger plate does not change.
  static bool isServingSizedUsual(IngredientMatch match) {
    final usual = match.defaultAmount;
    if (usual == null || match.toTaste) return false;
    final unit = usual.unit.trim().toLowerCase();
    return unit.isEmpty || unit == 'st' || isServing(unit);
  }

  static double? _pieces(num amount, String unit, IngredientMatch match) {
    final each = match.gramsPerUnit[unit];
    return each == null ? null : amount * each;
  }
}
