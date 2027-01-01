/// A row's food without its description, and what the description is misread
/// as. [name] is all the row says before the description, where that has to be
/// one food's name: "dill sauce or soy milk, plain" may be a sauce with milk.
typedef LoneRead = ({String food, String? name, LoneDescription kind});

/// A part of an English row that only says how the food is, and that a search
/// in the whole row reads as egg or milk: "white" is a registry name of egg
/// white, and with "unsweetened", "plain" or "(400ml)" kept in the name "milk"
/// is found before "coconut milk" (BUT-2758).
enum LoneDescription {
  white({'egg'}),
  ofMilk({'dairy', 'contains-lactose'});

  const LoneDescription(this.properties);

  /// What a match made by mistake on such a row holds.
  final Set<String> properties;

  /// The food of [raw] and what its description is misread as, when everything
  /// after the first comma or parenthesis is a describing word, [_amount] or
  /// punctuation. Any other word may be a food, so the row then has no lone
  /// description, and neither has one with a number beside "white": "sugar, 1
  /// white" is an egg white. "Plain" or an amount alone counts only after a
  /// food that is called a milk: "fish balls (400g)" may hold real milk.
  static LoneRead? of(String raw) {
    final choice = _whiteChoice.firstMatch(raw);
    if (choice != null) {
      final before = _wordsOf(choice[1]!.toLowerCase());
      final rest = _wordsOf(choice[3]!.toLowerCase());
      return before.every((w) => _words.contains(w) || _digit.hasMatch(w)) &&
              rest.every(_words.contains)
          ? (food: '${choice[1]}${choice[2]}', name: null, kind: white)
          : null;
    }
    final at = raw.indexOf(_start);
    if (at <= 0) return null;
    final head = raw.substring(0, at);
    final tail = raw.substring(at).toLowerCase();
    final words = _wordsOf(tail);
    final isWhite = words.remove('white');
    if (isWhite && _digit.hasMatch(tail)) return null;
    final isUnsweetened = words.remove('unsweetened');
    final isMilk = _milk.hasMatch(head);
    final isPlain = isMilk && words.remove('plain');
    final isVanilla = isMilk && words.remove('vanilla');
    final isAmount = isMilk && !isUnsweetened && _amount.hasMatch(tail);
    if (isWhite == (isUnsweetened || isPlain || isVanilla || isAmount)) {
      return null;
    }
    if (!words.every(_words.contains)) return null;
    final food = head.trim();
    return (
      food: food,
      name: isPlain || isVanilla || isAmount
          ? food.toLowerCase().replaceFirst(_lead, '')
          : null,
      kind: isWhite ? white : ofMilk,
    );
  }

  /// "medium" and "can" before a food's name, as the parser leaves them there.
  static bool isDescribing(String word) =>
      word == 'can' || word == 'cans' || _words.contains(word);

  static Set<String> _wordsOf(String text) =>
      _word.allMatches(text.replaceAll(_amount, ' ')).map((m) => m[0]!).toSet();

  static final _start = RegExp('[,;(]');
  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static final _digit = RegExp(r'\p{N}', unicode: true);
  static final _amount = RegExp(
    r'(?<![\p{L}\p{N}])\d+(?:[.,/]\d+)?\s*'
    r'(?:ml|dl|cl|l|g|kg|oz|ounces?|lbs?|cups?|cans?|tins?)(?![\p{L}\p{N}])',
    unicode: true,
  );

  static final _lead = RegExp(
    r'^[\p{N}\s.,/]*(?:(?:ml|dl|cl|l|g|kg|oz|ounces?|lbs?|cups?|cans?|tins?|'
    r'cartons?|tbsp|tsp|tablespoons?|teaspoons?)\.?\s+)?(?:of\s+)?',
    unicode: true,
  );
  static final _milk = RegExp(r'\smilk\s*$', caseSensitive: false);

  /// "1 white or yellow onion" and "1 white, yellow or red onion": a colour
  /// and one word after "or", since a longer rest may name an egg beside the
  /// onion.
  static final _whiteChoice = RegExp(
    r'^(|.*\s)white(?:\s+or|\s*,\s*(?:yellow|brown|red)\s+or)\s+'
    r'((?:yellow|brown|red)\s+\p{L}+)(?=$|[\s,;()])(.*)$',
    unicode: true,
    caseSensitive: false,
  );

  // Not "separated", "beaten" or "whisked", which are said of egg whites.
  static const _words = {
    'yellow', 'brown', 'red', 'canned', 'full', 'fat', 'or', 'and', //
    'chopped', 'finely', 'roughly', 'sliced', 'thinly', 'diced', 'minced',
    'peeled', 'grated', 'shredded', 'large', 'medium', 'small', 'fresh',
    'organic', 'optional',
  };
}
