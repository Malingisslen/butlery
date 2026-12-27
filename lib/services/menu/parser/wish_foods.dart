part of 'foods_in_doubt.dart';

/// The words and signs of a wish, and what each is: a food, a food someone may
/// be ill from, a day or a number.
class _WishFoods {
  _WishFoods(this._text, this._lexicon)
    : _nouns = DeniedFood.allergenNouns(_lexicon),
      _parts = [
        for (final m in _part.allMatches(_text))
          (word: m.group(0)!, start: m.start, end: m.end),
      ];

  final String _text;
  final Lexicon _lexicon;
  final Map<String, String> _nouns;
  final List<({String word, int start, int end})> _parts;

  /// A word, a sign that parts foods, or the hyphen of "ägg- och".
  static final _part = RegExp(r'[a-zåäö0-9]+|[,;:/&+()]|(?<=[a-zåäö])[-–]');

  static const _and = {'och', 'eller', 'samt', '&', '+', '/'};
  static const _hyphens = {'-', '–'};

  String _word(int at) => _parts[at].word;

  /// Whether the part at [at] joins two foods. "And" is duck in Swedish, so it
  /// joins only with a word right after it.
  bool _isAnd(int at) =>
      _and.contains(_word(at)) ||
      const {'and', 'or'}.contains(_word(at)) &&
          at > 0 &&
          at + 1 < _parts.length &&
          (_word(at + 1) == '/' ||
              !_and.contains(_word(at + 1)) && _word(at + 1) != ',');

  bool _isHyphen(int at) => _hyphens.contains(_word(at));

  String? _allergenOf(String word) =>
      _lexicon.of(LexiconCategory.allergenNounStems)[word] ??
      inflectedAllergenNoun(word, _lexicon) ??
      DeniedFood.allergenNamed(WishText.fold(word), _nouns) ??
      _english(word);

  /// The allergen an English name of a food means. The lexicon has none of
  /// them, so "no egg and nuts" is asked about and never read.
  static String? _english(String word) =>
      _englishFoods[word] ??
      (word.endsWith('s')
          ? _englishFoods[word.substring(0, word.length - 1)]
          : null);

  static const _englishFoods = {
    'gluten': 'gluten', 'wheat': 'gluten', 'rye': 'gluten', //
    'barley': 'gluten', 'lactose': 'laktos', 'dairy': 'mjölk',
    'milk': 'mjölk', 'egg': 'ägg', 'fish': 'fisk', 'salmon': 'fisk',
    'tuna': 'fisk', 'cod': 'fisk', 'soy': 'soja', 'soya': 'soja',
    'sesame': 'sesam', 'nut': 'nötter', 'peanut': 'jordnötter',
    'almond': 'trädnötter', 'cashew': 'trädnötter', 'walnut': 'trädnötter',
    'hazelnut': 'trädnötter', 'pecan': 'trädnötter',
    'pistachio': 'trädnötter', 'shellfish': 'skaldjur',
    'seafood': 'skaldjur', 'shrimp': 'kräftdjur', 'prawn': 'kräftdjur',
    'crab': 'kräftdjur', 'lobster': 'kräftdjur', 'crayfish': 'kräftdjur',
    'mussel': 'blötdjur', 'clam': 'blötdjur', 'oyster': 'blötdjur',
    'squid': 'blötdjur', 'mustard': 'senap', 'celery': 'selleri',
    'lupin': 'lupin', 'sulfite': 'sulfiter', 'sulphite': 'sulfiter',
  };

  /// "Glutenfri" and "selleriallergi" start as foods do, and are none.
  bool _isRisk(int at) =>
      !isAllergyWord(_word(at), _lexicon) &&
      (PlainWish.isRiskFood(WishText.fold(_word(at)), _nouns) ||
          _english(_word(at)) != null);

  bool _isAnyFood(int at) =>
      PlainWish.isFood(WishText.fold(_word(at)), _nouns) ||
      _english(_word(at)) != null;

  bool _isPlainFood(int at) =>
      !isAllergyWord(_word(at), _lexicon) && _isAnyFood(at);

  /// A food, or a word no list knows, where only a food is expected.
  bool _mayBeFood(int at) {
    final folded = WishText.fold(_word(at));
    return _isPlainFood(at) ||
        folded.length > 2 &&
            !isAllergyWord(_word(at), _lexicon) &&
            !_isCalendar(at) &&
            !SearchTerms.isFiller(folded) &&
            !SearchTerms.knows(folded);
  }

  /// "Ägg-", which goes on in the word that ends the list, food or not:
  /// "pollen- och nötfritt".
  bool _isCutShort(int at) =>
      at + 1 < _parts.length && _isHyphen(at + 1) && _mayBeFood(at);

  bool _isCalendar(int at) => _isCount(at) || _isDay(at);

  bool _isDay(int at) =>
      _lexicon.of(LexiconCategory.dayNames).containsKey(_word(at));

  /// "5" or "middagar".
  bool _isCount(int at) =>
      int.tryParse(_word(at)) != null ||
      const [
        LexiconCategory.numbers,
        LexiconCategory.mealStems,
      ].any((c) => _lexicon.of(c).containsKey(_word(at)));

  static final _bareAllergy = RegExp(
    r'^(?:allerg(?:i(?!v)|y)|intoleran|överkänslig)[a-zåäö]*$',
  );
  static final _freeEnding = RegExp(r'(?:fri|fritt|frit|fria|free)$');

  /// "Nötallergi", "nötintolerant".
  bool _isAllergyCompound(String word) =>
      allergyCompoundKey(word, _lexicon) != null ||
      looksLikeAllergyWord(word) &&
          !_bareAllergy.hasMatch(word) &&
          !_isFreeCompound(word);

  /// "Nötfritt", "gluten-free".
  bool _isFreeCompound(String word) =>
      word.length > 5 && _freeEnding.hasMatch(word);

  bool _isNo(String word) => RefusalReader.isNo(WishText.fold(word), _lexicon);

  List<int> _placesOf(List<String> words) => [
    for (var i = 0; i + words.length <= _parts.length; i++)
      if ([
        for (var k = 0; k < words.length; k++) _word(i + k) == words[k],
      ].every((same) => same))
        i,
  ];

  /// Where the part between two commas that holds [at] starts and ends.
  (int, int) _segment(int at) {
    bool isBreak(int i) => _word(i) == ',' || _word(i) == ';';
    var start = at.clamp(0, _parts.length - 1);
    var end = start;
    while (start > 0 && !isBreak(start - 1)) {
      start--;
    }
    while (end < _parts.length && !isBreak(end)) {
      end++;
    }
    return (start, end);
  }

  Iterable<int> _foodsIn(int start, int end) =>
      [for (var i = start; i < end; i++) i].where(_isRisk);

  bool _isOnlyFoods(int start, int end) =>
      start < end &&
      [for (var i = start; i < end; i++) i].every(
        (i) =>
            _isRisk(i) ||
            _isAnd(i) ||
            _isHyphen(i) ||
            // "Och så ägg", "och sen ägg".
            const {'så', 'sen', 'sedan'}.contains(_word(i)),
      );
}
