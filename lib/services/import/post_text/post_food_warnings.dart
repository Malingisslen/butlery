import 'package:butlery/services/import/post_text/post_food_existence.dart';
import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';

/// Knows the sentences that say what is in the food without a word such as
/// "innehåller": who should not eat it ("inte för nötallergiker"), and what
/// is simply there ("det finns ägg i", "OBS! Nötter").
abstract final class PostFoodWarnings {
  static const _celiac = r'celiaki(?:n|ker\p{L}*)?$|co?eliacs?$';
  static final _condition = RegExp(
    '$_celiac|allerg|intoleran|överkänslig|känslig|sensitiv',
    unicode: true,
  );

  /// Whether [word] is about allergy at all, "allergener" included.
  static bool isCondition(String word) => _condition.hasMatch(word);

  static final _allergy = RegExp(
    r'(?:allerg(?:i|in|ier\p{L}*|isk\p{L}*|iker\p{L}*|y|ies|ics?)|'
    r'intoleran\p{L}*|känslig\p{L}*|sensitiv\p{L}*|'
    '$_celiac)'
    r'(?:-?(?:vänlig\p{L}*|friendly))?$',
    unicode: true,
  );

  /// Whether [word] names an allergy or someone who has it.
  static bool isAllergy(String word) => _allergy.hasMatch(word);

  static final _onlyCeliac = RegExp(_celiac, unicode: true);
  static final _nut = RegExp(r'nöts?$');

  /// The foods in the first part of a word: "jordnötsallergi", "nötfri",
  /// "skaldjurs-". Tagging reads "nöt" as beef, so it becomes "nötter".
  static List<String> foodsOf(String word) {
    if (_onlyCeliac.hasMatch(word)) return const ['gluten'];
    final root = word
        .split(_condition)
        .first
        .replaceFirst(PostFoodTokens.freeEnding, '');
    return PostFoodWords.foodsIn(
      PostFoodWords.wordsOf(root).map(_asFood).join(' '),
    );
  }

  static String _asFood(String part) {
    if (part == 'nut') return 'nuts';
    if (_nut.hasMatch(part)) return part.replaceFirst(_nut, 'nötter');
    if (!part.endsWith('s')) return part;
    final stem = part.substring(0, part.length - 1);
    return PostFoodWords.isFood(stem) ? stem : part;
  }

  /// "Inte tål ägg", "can't tolerate milk": the "not" at [i] is about the
  /// eater and not about the food.
  static bool isNotTolerated(List<String> words, int i) =>
      PostFoodTokens.isNot(words[i]) &&
      (i > 0 && _tolerates.contains(words[i - 1]) ||
          i + 1 < words.length && _tolerates.contains(words[i + 1]));

  static const _tolerates = {'tål', 'tolerate', 'tolerates', 'tolererar'};

  static const _suits = {
    'passar', 'passande', 'lämplig', 'lämpligt', 'lämpliga', 'säker', //
    'säkert', 'säkra', 'trygg', 'tryggt', 'perfekt', 'perfekta', 'bra',
    'utmärkt', 'toppen', 'funkar', 'fungerar', 'ok', 'okej', 'safe',
    'suitable', 'perfect', 'great', 'good', 'ideal', 'fine', 'okay', 'works',
    'friendly',
  };
  static const _whoAndWhat = {
    'det', 'den', 'detta', 'denna', 'här', 'recept', 'receptet', 'rätten', //
    'är', 'även', 'också', 'både', 'helt', 'dig', 'er', 'dem', 'de', 'alla',
    'barn', 'gäster', 'personer', 'som', 'har', 'med', 'för', 'till', 'en',
    'ett', 'vid', 'it', "it's", 'this', 'is', 'the', 'recipe', 'dish',
    'for', 'you', 'with', 'people', 'those', 'anyone', 'everyone', 'guests',
    'kids', 'children', 'who', 'have', 'has', 'are', 'also', 'even', 'a',
    'an', 'both', 'completely', 'totally', 'perfectly',
  };
  static const _joins = {'och', 'eller', 'and', 'or', '&', '/', '+'};

  /// A claim in one letter per word, see [claimsIn].
  static final _claim = RegExp(
    r'^w*(?:s[sw]*(?:(?:fj*)*c(?:tw*f(?:jf)*)?[jw]*)+|(?:fj*)*c+s)[sw]*$',
  );

  /// The tokens of each claim that the food suits someone with an allergy:
  /// "passar dig med nötallergi", "safe for nut allergies".
  ///
  /// As strict as a denial: from one sign to the next every word must be in
  /// the form, or the foods count.
  static Set<int> claimsIn(List<String> words, bool Function(int) isFood) {
    final claimed = <int>{};
    var from = 0;
    var form = '';
    for (var i = 0; i <= words.length; i++) {
      final word = i < words.length ? words[i] : '.';
      if (word == ',' && form.contains('s') && !form.contains('c')) {
        form += 'j';
      } else if (const {'.', '!', ',', ';', '(', ')'}.contains(word)) {
        if (_claim.hasMatch(form)) {
          claimed.addAll([for (var j = from; j < i; j++) j]);
        }
        from = i + 1;
        form = '';
      } else {
        form += _letterOf(words, i, isFood);
      }
    }
    return claimed;
  }

  static String _letterOf(
    List<String> words,
    int i,
    bool Function(int) isFood,
  ) {
    final word = words[i];
    if (isAllergy(word)) {
      return word.endsWith('friendly') || word.contains('vänlig') ? 'cs' : 'c';
    }
    if (isNotTolerated(words, i)) return 'w';
    if (_tolerates.contains(word)) return 'ct';
    if (_suits.contains(word)) return 's';
    if (_whoAndWhat.contains(word)) return 'w';
    if (_joins.contains(word)) return 'j';
    if (word == 'mot' || word == 'to') return 't';
    return isFood(i) ? 'f' : 'x';
  }

  static bool _isEater(String word) =>
      isAllergy(word) || _tolerates.contains(word);

  static const _alerts = {
    'obs', 'observera', 'varning', 'varningen', 'varnas', 'varnar', 'akta', //
    'warning', 'caution', 'beware', 'attention', 'alert', 'disclaimer', '⚠',
  };

  /// Ordinary words too ("it's important that the butter is cold"), so they
  /// count only at the start of a clause or before a sign.
  static const _weakAlerts = {
    'viktigt', 'notera', 'nb', 'note', 'notice', 'important', 'careful', //
  };
  static const _alertPairs = {
    'se': 'upp', 'heads': 'up', 'watch': 'out', 'look': 'out', //
  };

  static final _inWord = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static bool _isAlert(List<String> words, int i) {
    bool isSign(int j) =>
        j < 0 || j >= words.length || !_inWord.hasMatch(words[j]);
    return _alerts.contains(words[i]) ||
        i + 1 < words.length && _alertPairs[words[i]] == words[i + 1] ||
        _weakAlerts.contains(words[i]) && (isSign(i - 1) || isSign(i + 1));
  }

  /// Whether a sentence says something about what is in the food without a
  /// word such as "innehåller". Every food in it then counts, whatever words
  /// stand between.
  static bool triggers(List<String> words) {
    if (words.any(_isEater)) return true;
    for (var i = 0; i < words.length; i++) {
      if (_isAlert(words, i)) return true;
    }
    return PostFoodExistence.states(words);
  }
}
