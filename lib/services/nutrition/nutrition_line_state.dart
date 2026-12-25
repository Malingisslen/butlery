import 'package:butlery/services/nutrition/nutrition_key.dart';

/// What a recipe line says about the state of its food, checked against the
/// food it was matched to: "kokt ris" is not raw rice, "1 hel kyckling" is
/// not all meat, and "olja till fritering" is not eaten. Pure rules over the
/// line's words and Livsmedelsverket's food name; no table of its own beyond
/// the edible shares below.
class NutritionLineState {
  NutritionLineState._();

  /// Whether the line is something to serve with, by its section or words.
  static bool isServed(String? section, String raw) =>
      section != null && _servedSection.hasMatch(section) ||
      _servedText.hasMatch(raw);

  static final _servedSection = RegExp(
    r'^\s*(till\s+)?(servering(en)?|garnering|dekoration|tillbehör)\s*:?\s*$',
    caseSensitive: false,
  );
  static final _servedText = RegExp(
    r'(^|[\s,(])till servering(en)?(?=$|[\s,.)])',
    caseSensitive: false,
  );

  /// A line for frying fat or cooking water: poured away after cooking, so
  /// listed under "Ingår inte" and never counted (Malin 16 Dec, as
  /// frityrfett).
  static bool isPouredAway(String text) => _pouredAway.hasMatch(text);

  /// A line for deep-frying fat. Part of it is soaked up by the food, an
  /// amount the recipe never states.
  static bool isDeepFrying(String text) => _deepFrying.hasMatch(text);

  /// A line offering a choice ("färsk eller torkad basilika"): a state word
  /// in it may belong to the other food.
  static bool isChoice(String text) => _choice.hasMatch(text);

  /// The state words of the recipe line, written as the table's names begin
  /// ("kokt ris", "kokta kikärtor"), to put in front of the parsed name: the
  /// import parser drops them ("3 dl kokt pasta" → "pasta") and a line can
  /// give them after the food ("fast potatis, kokta med skal").
  static List<String> prefixes(String text) {
    final out = <String>{};
    for (final w in _states(text)) {
      final plain = _plain[w] ?? w;
      if (_cooked.contains(plain)) {
        out.addAll(const ['kokt', 'kokta']);
      } else {
        out.add(plain);
      }
    }
    return out.toList();
  }

  // "Färdigkokta bönor" are the table's "kokta bönor".
  static const _plain = {'färdigkokt': 'kokt', 'färdigkokta': 'kokta'};

  /// The line's state words. "lätt" before a participle is how something is
  /// done ("lätt vispad"), not the light kind of the food.
  static Set<String> _states(String text) {
    final words = NutritionKey.lookupKey(text).split(' ');
    return {
      for (var i = 0; i < words.length; i++)
        if (_allStates.contains(words[i]) &&
            // "ej light", "inte kokt": the state is denied, not named.
            !(i > 0 && _negation.contains(words[i - 1])) &&
            !(_light.contains(words[i]) &&
                i + 1 < words.length &&
                _participle.hasMatch(words[i + 1])))
          words[i],
    };
  }

  static final _choice = RegExp(
    r'(?<![a-zåäö])eller(?![a-zåäö])',
    caseSensitive: false,
  );
  static final _participle = RegExp(r'(?:ad|ade|at|ada|kt|kta|tad|tat)$');

  /// How much bigger or smaller than the table's usual piece a counted piece
  /// is, from a size word on the line ("4 stora potatisar"); 1 without one.
  /// The table weighs a medium piece. An egg's size class moves its weight
  /// by a tenth, too little to count.
  static double pieceSize(String text, String foodName) {
    if (foodName.toLowerCase().startsWith('ägg')) return 1;
    final words = NutritionKey.lookupKey(text).split(' ');
    if (words.any(_large.contains)) return _largeFactor;
    if (words.any(_small.contains)) return _smallFactor;
    return 1;
  }

  static const _large = {'stor', 'stora', 'stort'};
  static const _small = {'liten', 'litet', 'små'};
  static const double _largeFactor = 1.5;
  static const double _smallFactor = 0.6;

  static const _negation = {'ej', 'inte', 'utan', 'icke'};

  static final _allStates = {..._cooked, ..._dried, ..._smoked, ..._light};

  /// The line names a state the matched food is not in. Counting it would
  /// give a confident wrong figure (dry rice for cooked, fresh mushroom for
  /// dried), so the line is treated as unmatched instead.
  static bool conflicts(String lineText, String foodName) {
    if (isChoice(lineText)) return false;
    final words = _states(lineText);
    final food = foodName.toLowerCase();
    final raw = _raw.hasMatch(food);
    if (words.any(_cooked.contains) &&
        (food.contains('okokt') || food.contains('torkad') || raw) &&
        !food.contains(' kokt') &&
        !food.startsWith('kokt')) {
      return true;
    }
    // Pasta, rice and the like are sold uncooked, which is dry.
    if (words.any(_dried.contains) &&
        !food.contains('okokt') &&
        !food.contains('tork') &&
        !food.contains('torr') &&
        !food.contains('pulver')) {
      return true;
    }
    if (words.any(_smoked.contains) && raw && !food.contains('rökt')) {
      return true;
    }
    if (words.any(_light.contains) && !food.contains('lätt')) {
      final fat = _fatPercent.firstMatch(food);
      if (fat != null &&
          double.parse(fat.group(1)!.replaceAll(',', '.')) >= _fullFatFrom) {
        return true;
      }
    }
    return false;
  }

  /// The share of the stated weight that is eaten, for a line whose weight
  /// includes bone or shell; null when all of it is eaten. Livsmedelsverket's
  /// values are per 100 g edible part, so the bone must come off first.
  /// Shares are USDA SR Legacy refuse figures (edible = 1 − refuse), an
  /// estimate the screen marks "Uppskattad" (Malin 16 Dec).
  ///
  /// [weighed] says the grams come from a weight the recipe states; a rule
  /// for a food whose piece weight in the table is already edible (a fish
  /// counted per portion) applies only then.
  static double? edibleShare(
    String lineName,
    String foodName, {
    required bool weighed,
  }) {
    final key = NutritionKey.lookupKey(lineName);
    final food = foodName.toLowerCase();
    for (final rule in _edible) {
      if (rule.line.hasMatch(key) &&
          !(rule.unless?.hasMatch(key) ?? false) &&
          rule.food(food) &&
          (weighed || !rule.weighedOnly)) {
        return rule.share;
      }
    }
    return null;
  }

  // A litre of oil or half a kilo of fat in one line is a bath to cook in, not
  // an ingredient. The amount is bounded from the left by hand: Dart's `\b`
  // knows only ASCII letters, and "0,5 l" must not read as 5 nor "1/2 l" as 2.
  static const _fat =
      r'(?:rapsolja|matolja|solrosolja|olivolja|kokosfett|palmolja|matfett|olja)';
  static const _fatBath =
      r'(?<![\d,./])(?:(?:[5-9]\d\d|\d{4,})\s*g|[1-9]\d*(?:[.,]\d+)?\s*(?:l|liter)|(?:[6-9]|\d{2,})\s*dl)\s+'
      '$_fat(?![a-zåäö])';

  // The fat itself, never a fried product ("friterad lök").
  static final _deepFrying = RegExp(
    r'(?:till|för|i)\s+(?:frityr\w*|friter\w*|fritös\w*)'
    r'|friteringsolja|frityrolja|frityrfett|olja\s+att\s+fritera|'
    '$_fatBath',
    caseSensitive: false,
  );

  static final _pouredAway = RegExp(
    r'(?:till|för|i)\s+(?:frityr\w*|friter\w*|fritös\w*|kokvatt\w*|pastavatt\w*)'
    r'|friteringsolja|frityrolja|frityrfett|olja\s+att\s+fritera|'
    '$_fatBath',
    caseSensitive: false,
  );

  static const _cooked = {
    'kokt',
    'kokta',
    'kokad',
    'kokade',
    'kokat',
    'färdigkokt',
    'färdigkokta',
  };
  static const _dried = {'torkad', 'torkade', 'torkat'};
  static const _smoked = {'rökt', 'rökta'};
  static const _light = {'light', 'lätt'};

  // Livsmedelsverket writes "rå" as its own word: "Gris kött rå", "Ägg
  // rått".
  static final _raw = RegExp(r'(?:^|\s)rå(?:tt|a)?(?:\s|$)');
  static final _fatPercent = RegExp(r'fett(?: ca)? (\d+(?:[.,]\d+)?)%');

  /// A food at this fat percentage or above is the full-fat kind, not light.
  static const double _fullFatFrom = 17;

  static final List<_EdibleRule> _edible = [
    // Whole broiler, raw: refuse 32 % (bone).
    _EdibleRule(RegExp(r'\bhela? kycklinga?r?\b|\bkyckling hel\b'), 0.68),
    // Drumsticks with bone: refuse about 30 %. Thighs are left out: the
    // table weighs "kycklinglår" as meat, 70 g a piece.
    _EdibleRule(RegExp(r'kycklingklubb|kycklingben|kycklingdrumstick'), 0.70),
    // Wings: refuse 46 %.
    _EdibleRule(RegExp(r'kycklingving'), 0.54),
    // Pork spareribs: refuse about 28 % (bone).
    _EdibleRule(RegExp(r'revbensspjäll'), 0.72),
    // Lamb shank with the bone in: a hand estimate (not a USDA figure) that
    // about half of the weight is bone.
    _EdibleRule(RegExp(r'lammlägg|lammskank|lammskenben'), 0.5),
    // Shell-on prawns with heads, as sold cooked in Sweden: about half is
    // shell and head.
    _EdibleRule(
      RegExp(r'med skal|oskalade'),
      0.45,
      food: (f) => f.contains('räka'),
    ),
    // Potatoes and root vegetables are weighed as bought and peeled before
    // they are eaten; the table's raw rows are the peeled part. Hand
    // estimates of the peeling waste (USDA SR Legacy refuse lists 11 % for
    // carrot, 15 % for parsnip and 19 % for potato), not exact figures. A
    // potato is cut only when the row says it is peeled after weighing
    // ("potatis, skalad"): the older hand-counted recipes weigh a plain
    // "potatis" whole. A row that says the skin stays on, or that the weight
    // is already peeled ("skalad potatis"), is left alone.
    _EdibleRule(
      RegExp(
        r'(?:^|\s)potatis(?:ar|en)?(?=\s|$).*\bskal(?:ad|ade|at|as)\b',
      ),
      0.81,
      food: (f) => f.startsWith('potatis') && _raw.hasMatch(f),
      unless: _skinOnOrPeeled,
    ),
    _EdibleRule(
      RegExp(r'(?:^|\s)(?:morot|morötter|morötterna)(?=\s|$)'),
      0.89,
      food: (f) => f == 'morot',
      unless: _skinOnOrPeeled,
    ),
    _EdibleRule(
      RegExp(r'(?:^|\s)palsternack(?:a|or|an)?(?=\s|$)'),
      0.85,
      food: (f) => f.startsWith('palsternacka'),
      unless: _skinOnOrPeeled,
    ),
    // Flour or crumbs named as the coating: only part of it stays on the
    // food. A hand estimate, not a measured figure.
    _EdibleRule(
      RegExp(r'\bpanering(?:en)?\b|\b(?:till|att)\s+(?:panera|vända|vänd)\w*'),
      0.5,
      food: (f) => f.startsWith('vetemjöl') || f.startsWith('ströbröd'),
    ),
    // A whole raw fish, gutted, head on: refuse about 45 %.
    _EdibleRule(
      RegExp(r'\bhela?\b'),
      0.55,
      food: (f) => _raw.hasMatch(f) && _fish.any(f.startsWith),
      weighedOnly: true,
    ),
  ];

  static final _skinOnOrPeeled = RegExp(
    r'med skal|oskalad|skalad[ea]?\s+(?:\S+\s+)?(?:potatis|mor|palsternack)',
  );

  static const _fish = [
    'torsk',
    'lax',
    'sill',
    'strömming',
    'makrill',
    'abborre',
    'gädda',
    'gös',
    'röding',
    'öring',
    'sej',
    'kolja',
    'rödspätta',
    'flundra',
    'sik',
    'piggvar',
    'kummel',
    'havsabborre',
    'braxen',
  ];
}

class _EdibleRule {
  final RegExp line;
  final double share;
  final bool Function(String food) food;
  final bool weighedOnly;
  final RegExp? unless;

  _EdibleRule(
    this.line,
    this.share, {
    bool Function(String food)? food,
    this.weighedOnly = false,
    this.unless,
  }) : food = food ?? _any;

  static bool _any(String _) => true;
}
