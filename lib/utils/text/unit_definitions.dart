/// Comprehensive measurement unit definitions for Swedish and American cooking systems.
/// Provides unit recognition for ingredient parsing.
class UnitDefinitions {
  UnitDefinitions._();

  /// Comprehensive measurement unit recognition supporting Swedish and American cooking systems.
  /// Organized by category for optimal recognition and conversion accuracy.
  ///
  /// **Swedish Measurements:**
  /// - Weight: g, kg, hg, dag, mg
  /// - Volume: dl, l, ml, cl
  /// - Cooking: msk (matsked), tsk (tesked), krm (kryddmått)
  /// - Packaging: burk, pkt, förpackning, påse, ask, flaska
  /// - Counting: st, bit, skiva, klyfta, port, etc.
  ///
  /// **American Measurements:**
  /// - Volume: cup, fl oz, tbsp, tsp, pint, quart, gallon
  /// - Weight: lb, oz, pound, ounce
  static const Set<String> standaloneUnits = {
    // Swedish units
    'g', 'kg', 'hg', 'dag', 'mg',
    'dl', 'l', 'ml', 'cl',
    'msk', 'tsk', 'krm',
    'burk', 'pkt', 'förpackning', 'förpackningar', 'förp', 'påse', 'påsar',
    'ask', 'flaska', 'flaskor',
    'st',
    'styck',
    'stycken',
    'bit',
    'bitar',
    'skiva',
    'skivor',
    'skvätt',
    'nypa',
    'klyfta', 'klyftor', 'sked',
    'glas', 'kopp', 'mugg', 'port', 'portioner', 'pers', 'personer',
    'knippe', 'knippen', 'kruka', 'krukor', 'bunt', 'buntar', 'bunch',
    'blad', 'kvist', 'kvistar', 'tube', 'tub',
    'kasse', 'låda', 'burkar', 'paket',
    // Informal Swedish measures
    'näve', 'nävar', 'gnutta', 'klick', 'droppe', 'droppar',
    // Length measures (for "3 cm ingefära")
    'cm', 'mm',

    // Swedish full-word unit forms
    'matsked', 'matskedar', 'tesked', 'teskedar', 'kryddmått',
    'gram', 'kilo', 'liter', 'deciliter', 'milliliter',

    // American & English units
    'cup', 'cups', 'oz', 'fl oz', 'floz', 'tbsp', 'tsp',
    'lb', 'lbs', 'pound', 'pounds', 'ounce', 'ounces',
    'pint', 'pints', 'quart', 'quarts', 'gallon', 'gallons',
    'tablespoon', 'tablespoons', 'teaspoon', 'teaspoons',
    'stick', 'sticks', 'clove', 'cloves', 'can', 'cans', 'tin', 'tins',
    'slice', 'slices', 'pinch', 'pinches', 'dash',
    'sprig', 'sprigs', 'stalk', 'stalks', 'head', 'heads',
    'package', 'packages', 'pkg', 'pack', 'packs', 'packet', 'packets',
    'bag', 'bags', 'jar', 'jars', 'bottle', 'bottles',
    'handful', 'handfuls', 'cube', 'cubes',
    'piece', 'pieces', 'pc', 'pcs', 'serving', 'servings', 'bunches',
  };

  /// Checks if a word is a known measurement unit (case-insensitive).
  static bool isKnownUnit(String word) {
    return standaloneUnits.contains(word.toLowerCase());
  }

  /// Spellings of one unit that are not its short form. A count noun the
  /// list shows in plural ("3 skivor") keeps its spelling here.
  static const Map<String, String> _shortForms = {
    'matsked': 'msk',
    'matskedar': 'msk',
    'tesked': 'tsk',
    'teskedar': 'tsk',
    'kryddmått': 'krm',
    'gram': 'g',
    'kilo': 'kg',
    'liter': 'l',
    'deciliter': 'dl',
    'milliliter': 'ml',
    'styck': 'st',
    'stycken': 'st',
    'förpackning': 'förp',
    'förpackningar': 'förp',
    'paket': 'pkt',
    'påsar': 'påse',
    'flaskor': 'flaska',
    'burkar': 'burk',
    'bitar': 'bit',
    'klyftor': 'klyfta',
    'tub': 'tube',
    'cups': 'cup',
    'tablespoon': 'tbsp',
    'tablespoons': 'tbsp',
    'teaspoon': 'tsp',
    'teaspoons': 'tsp',
    'lbs': 'lb',
    'pound': 'lb',
    'pounds': 'lb',
    'ounce': 'oz',
    'ounces': 'oz',
    'floz': 'fl oz',
    'pints': 'pint',
    'quarts': 'quart',
    'gallons': 'gallon',
    'sticks': 'stick',
    'cloves': 'clove',
    'cans': 'can',
    'tins': 'tin',
    'pinches': 'pinch',
    'packages': 'package',
    'packets': 'packet',
    'packs': 'pack',
    'bags': 'bag',
    'jars': 'jar',
    'bottles': 'bottle',
    'bunches': 'bunch',
    'cubes': 'cube',
    'stalks': 'stalk',
    'heads': 'head',
    'handfuls': 'handful',
    'servings': 'serving',
  };

  static const Map<String, String> _englishMetric = {
    'milliliters': 'milliliter',
    'millilitre': 'milliliter',
    'millilitres': 'milliliter',
    'deciliters': 'deciliter',
    'liters': 'liter',
    'litre': 'liter',
    'litres': 'liter',
    'grams': 'gram',
    'kilogram': 'kg',
    'kilograms': 'kg',
  };
  static final RegExp _englishMetricRe = RegExp(
    r'(?<=[\d½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗]\s*)'
    '(?:${_englishMetric.keys.join('|')})'
    r'(?![\p{L}\p{N}-])',
    caseSensitive: false,
    unicode: true,
  );

  /// [line] with "500 milliliters" as "500 milliliter". Rewritten in the line
  /// because the server mirrors [_shortForms].
  static String withMetric(String line) => line.replaceAllMapped(
    _englishMetricRe,
    (m) => _englishMetric[m[0]!.toLowerCase()]!,
  );

  /// The one spelling a unit is stored, summed and shown under: "Matsked"
  /// and "msk" are the same unit. An unknown unit comes back lowercased.
  static String canonical(String unit) {
    final lower = unit.toLowerCase().trim();
    return _shortForms[lower] ?? lower;
  }

  /// Multiplier to the family's base unit, and that base unit, for units
  /// that convert (volume to ml, weight to g). Spoons use their standard ml
  /// equivalence; US volume and weight measures match `SmartUnitConverter` so
  /// mixed-system recipes merge and deduct instead of landing in extraAmounts.
  static const Map<String, (double, String)> _baseFactors = {
    'l': (1000.0, 'ml'),
    'dl': (100.0, 'ml'),
    'cl': (10.0, 'ml'),
    'ml': (1.0, 'ml'),
    'msk': (15.0, 'ml'),
    'tsk': (5.0, 'ml'),
    'krm': (1.0, 'ml'),
    'tbsp': (15.0, 'ml'),
    'tsp': (5.0, 'ml'),
    'cup': (237.0, 'ml'),
    'fl oz': (29.6, 'ml'),
    'pint': (473.0, 'ml'),
    'quart': (946.0, 'ml'),
    'gallon': (3790.0, 'ml'),
    'kg': (1000.0, 'g'),
    'hg': (100.0, 'g'),
    'g': (1.0, 'g'),
    'mg': (0.001, 'g'),
    'lb': (454.0, 'g'),
    'oz': (28.3, 'g'),
  };

  /// Null for a unit with no convertible family ("st", "klyfta", unknown).
  static (double, String)? baseFactor(String unit) =>
      _baseFactors[canonical(unit)];
}
