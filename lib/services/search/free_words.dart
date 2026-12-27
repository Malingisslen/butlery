/// Writes the ways of typing "glutenfri" as that one word, so each is read as
/// the demand it is and never as a search for gluten. Pure.
class FreeWords {
  const FreeWords._();

  static String join(String query) => query
      .replaceAllMapped(_ampersand, (match) => '${match[1]} and ')
      .replaceAllMapped(
        _english,
        (match) => [
          for (final food in _englishFood.allMatches(match[0]!))
            '${_foods[food[0]!.toLowerCase()]}fri',
        ].join(' '),
      )
      .replaceAllMapped(_parted, (match) => '${match[1]}${match[2]}')
      .replaceAllMapped(_shared, (match) => '${match[1]}fri ')
      .replaceAllMapped(_listed, (match) => '${match[1]}fri ');

  /// "min kompis har celiaki, vad funkar?" asks for food without gluten. Only
  /// when [saysMore] finds no food beside it: "nötallergi och räkor" may refuse
  /// both, and stays for the reader of a no.
  static String withCondition(
    String query,
    bool Function(String rest) saysMore,
  ) {
    final match = _condition.firstMatch(query);
    if (match == null) return query;
    if (saysMore(query.replaceRange(match.start, match.end, ' '))) return query;
    final food = match[1]?.toLowerCase() ?? 'gluten';
    return query.replaceRange(match.start, match.end, '${food}fri');
  }

  static const _foods = {
    'gluten': 'gluten', 'wheat': 'gluten', 'lactose': 'laktos', //
    'dairy': 'mjölk',
    'milk': 'mjölk',
    'egg': 'ägg',
    'peanut': 'jordnöt',
    'soya': 'soja',
    'nut': 'nöt', 'soy': 'soja', 'sesame': 'sesam', 'sugar': 'socker',
    'meat': 'kött', 'shellfish': 'skaldjurs', 'fish': 'fisk',
  };
  static final _anyFood = '(?:${_foods.keys.join('|')})';
  static final _englishFood = RegExp(_anyFood, caseSensitive: false);

  /// "nut, egg and gluten free": every one of them.
  static final _english = RegExp(
    '(?<![$_letter])(?:${_anyFood}s?-?$_and|(?!(?:fish|meat|shellfish) +$_englishEnd)'
    '${_anyFood}s?-? +)*$_englishEnd',
    caseSensitive: false,
  );
  static final _englishEnd = '${_anyFood}s?[ -]?free(?![$_letter])';

  /// "almond & gluten free" is "almond and gluten free", which [unclearBeside]
  /// takes as a list in the English way.
  static final _ampersand = RegExp(
    '([$_letter]{3,}) *[&+] *(?=(?:[$_letter]+$_and)*$_englishEnd)',
    caseSensitive: false,
  );

  /// What stands between the foods of one list. An "eller" keeps both out too:
  /// "gluten eller laktosfritt" asks for neither, not for a dish with gluten.
  static const _and =
      '(?: *[,/&+] *(?:(?:och|samt|eller|and|or) +)?| +'
      '(?:och/eller|and/or|och|samt|eller|and|or) +)';

  static const _letter = 'a-zåäöéA-ZÅÄÖÉ';

  /// Someone who has it must do without the food: "nötallergi, baka nåt".
  static final _condition = RegExp(
    '(?<![$_letter])(?:celiaki|celiakin|'
    '(gluten|laktos|mjölk|ägg|nöt|jordnöt|soja|fisk|skaldjurs|sesam)-?'
    '(?:allergi|intolerans|allergiker|allergisk|intolerant)(?:t|a|en|er|s)?)'
    '(?![$_letter])',
    caseSensitive: false,
  );

  /// "gluten-fri" and "gluten fritt", but not "helt fritt från gluten".
  static final _parted = RegExp(
    '([$_letter]{3,})[ -](fri(?:tt|a)?)(?![$_letter])(?! +(?:från|fran|fr))',
    caseSensitive: false,
  );

  /// "mjölk- samt äggfritt": the "fritt" is for both.
  static final _shared = RegExp(
    '([$_letter]{3,})-(?:$_and| +)'
    '(?=(?:[$_letter]+-?(?:$_and| +))*$_freeEnd)',
    caseSensitive: false,
  );
  static const _freeEnd = '[$_letter]{3,}fri(?:tt|a)?(?![$_letter])';

  /// "gluten, mjölk och äggfritt": all of them are kept out.
  static final _listed = RegExp(
    '(?<![$_letter])(gluten|laktos|mjölk|ägg|jordnöt|nöt|soja|sesam|senap|'
    'selleri)$_and(?=(?:[$_letter]+$_and)*$_freeEnd)',
    caseSensitive: false,
  );

  /// A word that shares a list with a "-fri" word: "celery, egg and gluten
  /// free".
  static final _beside = RegExp(
    '(?<![$_letter])([$_letter]{3,})-?($_and)'
    '(?=(?:[$_letter]+-?$_and)*([$_letter]{3,})fri(?:tt|a)?(?![$_letter]))',
    caseSensitive: false,
  );

  /// Foods that name a dinner of their own. "Räkor och glutenfritt" is prawns
  /// without gluten, while "mandel och glutenfritt" is free from both.
  static final _dish = RegExp(
    '^(?:räk|scampi|lax|torsk|sill|tonfisk|fisk|skaldjur|mussl|hummer|kräft|'
    'krabb|pasta|spag|makaron|lasagne|nudl|bröd|kak|pannkak|våffl|pizz|paj|'
    'tårt|bull|omelett|glass|ost|salmon|shrimp|prawn|fish|bread|cake|noodle|'
    'pancake|cookie)',
    caseSensitive: false,
  );
  static final _softly = RegExp('^ *(?:,|och |samt |& *|[+] *) *(?:och )?\$');
  static final _free = RegExp(_freeEnd, caseSensitive: false);
  static final _seafood = RegExp(
    '^(?:fisk|skaldjur|kräftdjur|blötdjur|räk)',
    caseSensitive: false,
  );

  /// Whether [text] asks for [food] beside a "-fri" word: "ost och
  /// glutenfritt", "glutenfritt och nötter".
  static bool isAskedFor(String text, String food) {
    final name = RegExp.escape(food);
    bool has(String pattern) =>
        RegExp(pattern, caseSensitive: false).hasMatch(text);
    return _dish.hasMatch(food) && has('$name +(?:och|samt|&|[+]) ') ||
        has('fri(?:tt|a)? +(?:och|samt|&|[+]) +$name') ||
        // "egg free and soy", whose "egg free" is "äggfri" here.
        RegExp(r'^soya?$', caseSensitive: false).hasMatch(food) &&
            has('fri +and +$name');
  }

  /// The first word of a [join]ed text that may be one of the foods to do
  /// without, of those that [namesAllergen]. One dish beside one "-fri" word
  /// is a wish for it; anything longer is a list, and is asked about.
  static String? unclearBeside(
    String joined,
    bool Function(String word) namesAllergen,
  ) {
    final beside = [
      for (final match in _beside.allMatches(joined))
        if (namesAllergen(match[1]!)) match,
    ];
    if (beside.length == 1 &&
        _free.allMatches(joined).length == 1 &&
        _dish.hasMatch(beside.single[1]!) &&
        _softly.hasMatch(beside.single[2]!) &&
        !_seafood.hasMatch(beside.single[3]!)) {
      return null;
    }
    return beside.firstOrNull?[1];
  }
}
