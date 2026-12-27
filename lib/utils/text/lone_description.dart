/// A word that is a registry name of egg or milk, and on some English rows only
/// says how another food is: "white" of an onion, "unsweetened" of a coconut
/// milk (BUT-2758).
enum LoneDescription {
  white({'egg'}),
  unsweetened({'dairy', 'contains-lactose'});

  const LoneDescription(this.properties);

  /// What a match made by mistake on such a row holds.
  final Set<String> properties;

  /// The food of [raw] and the word that describes it, when everything after
  /// the first comma or parenthesis is a word in [_words], [_amount] or
  /// punctuation. Any other word may be a food, so the row then has no lone
  /// description, and neither has one with a number beside "white": "sugar, 1
  /// white" is an egg white.
  static ({String food, LoneDescription word})? of(String raw) {
    final at = raw.indexOf(_start);
    if (at <= 0) return null;
    final tail = raw.substring(at).toLowerCase();
    final words = _word
        .allMatches(tail.replaceAll(_amount, ' '))
        .map((m) => m[0]!)
        .toSet();
    final found = values.where((v) => words.contains(v.name)).toList();
    if (found.length != 1) return null;
    final word = found.single;
    if (!words.difference({word.name}).every(_words.contains)) return null;
    if (word == white && _digit.hasMatch(tail)) return null;
    return (food: raw.substring(0, at).trim(), word: word);
  }

  /// "medium" and "can" before a food's name, as the parser leaves them there.
  static bool isDescribing(String word) =>
      word == 'can' || _words.contains(word);

  static final _start = RegExp('[,;(]');
  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static final _digit = RegExp(r'\p{N}', unicode: true);
  static final _amount = RegExp(
    r'(?<![\p{L}\p{N}])\d+(?:[.,/]\d+)?\s*'
    r'(?:ml|dl|cl|l|g|kg|oz|ounces?|lbs?|cups?|cans?|tins?)(?![\p{L}\p{N}])',
    unicode: true,
  );

  // Not "separated", "beaten" or "whisked", which are said of egg whites.
  static const _words = {
    'yellow', 'brown', 'red', 'canned', 'full', 'fat', 'or', 'and', //
    'chopped', 'finely', 'roughly', 'sliced', 'thinly', 'diced', 'minced',
    'peeled', 'grated', 'shredded', 'large', 'medium', 'small', 'fresh',
    'organic', 'optional',
  };
}
