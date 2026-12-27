import 'package:butlery/utils/text/ingredient_alternatives.dart';

/// Where a registry name may sit inside a recipe line's name, or the line's
/// name inside a registry name, for the fuzzy ingredient match to count it.
///
/// Both strings arrive folded to a-z by the repository's normaliser.
abstract final class CompoundHead {
  static final _letter = RegExp('[a-zåäöéü]');

  /// Endings a food name takes in a recipe line: plural, definite form and
  /// the compound-linking s ("äggvitor", "oliver", "skinkan").
  static const _inflections = {
    '',
    'a',
    'e',
    'n',
    'r',
    's',
    't',
    'ar',
    'er',
    'or',
    'en',
    'et',
    'na',
  };

  /// "äpplet" and "spenatet" take their ending after a vowel or as "-et", so a
  /// bare "t" after a consonant makes another word: "malt" is not the fish
  /// "mal" (BUT-2700).
  static final _endsInVowel = RegExp(r'[aeiouyåäöéü]$');

  static bool _isInflection(String word, String rest) =>
      _inflections.contains(rest) &&
      (rest != 't' || _endsInVowel.hasMatch(word));

  static final _bottle = RegExp(r'flask(?:a|or)$');

  /// Whether [key] only happens to end the word it is found in: "gammal" and
  /// "mellanmål" hold no catfish, "malna" is ground, "grovmalen" holds no ale,
  /// and "räksmörgås" no goose (BUT-2700). A "ring" is a sausage only as one:
  /// not in "servering" or "lökring" (BUT-2773). Folded, "sprayflaska" is spelled
  /// like "fläsk" and "läsk" with an ending.
  static bool _onlySharesLetters(String word, String key, int before) =>
      switch (key) {
        'mal' || 'ale' || 'rye' => word != key,
        'gas' => word.substring(0, before).endsWith('smor'),
        'flask' || 'lask' => _bottle.hasMatch(word),
        'ring' => before > 0 && !word.substring(0, before).contains('korv'),
        _ => false,
      };

  /// Words naming a part or form of the food before them, so the food stays
  /// what the row is made of: "paprikapulver", "äggvita", "brödskivor".
  static const _partWords = {
    'pulver',
    'pulv',
    'karn',
    'karna',
    'karnor',
    'fro',
    'fron',
    'skiva',
    'skivor',
    'skiv',
    'vit',
    'vita',
    'vitor',
    'gula',
    'gulor',
    'bit',
    'bitar',
    'flingor',
  };

  /// Part words as the lookup's own singular attempts leave them ("bitar"
  /// tried as "bite" is "chicken bites").
  static const _cutParts = {'bita', 'bite', 'skive'};

  /// Words that end a registry name without naming a food of their own.
  static const _notAFood = {
    'alternativ',
    'blandning',
    'ersattning',
    'mix',
    'farsk',
    'farska',
    'torkad',
    'torkade',
    'pulv',
    'pulver',
  };

  static final _freeOf = RegExp(
    r'(fri|fritt|fria|vegansk[at]?|vegetarisk[at]?|vaxtbaserade?|vaxtbaserat|vaxt)$',
  );

  static final _vegetarian = RegExp(r'^(?:vegansk|vegetarisk)[at]?$');

  static final _preposition = RegExp(r'\b(i|med|pa|och|utan|till)\s+$');

  static int _lettersBefore(String s, int index) {
    var n = 0;
    while (index - n - 1 >= 0 && _letter.hasMatch(s[index - n - 1])) {
      n++;
    }
    return n;
  }

  static String _lettersAfter(String s, int end) {
    var n = end;
    while (n < s.length && _letter.hasMatch(s[n])) {
      n++;
    }
    return s.substring(end, n);
  }

  /// Swedish compounds put the food last ("sidfläsk" is fläsk), so a name
  /// found inside a word counts only as that word's head: what follows it is
  /// an inflection, and a stem before it is at least three letters.
  /// "randigt fläsk" holds "läsk" behind a one-letter stem, "frukostflingor"
  /// holds "ost" mid-word, "plommontomater" holds "plommon" as a modifier
  /// (BUT-2573).
  static bool _isHeadAt(String haystack, int start, int end) {
    final before = _lettersBefore(haystack, start);
    if (before > 0 && _saysNoFood(haystack, start - before)) return false;
    final found = haystack.substring(start, end);
    if (_onlySharesLetters(
      _lettersAfter(haystack, start - before),
      found,
      before,
    )) {
      return false;
    }
    return (before == 0 || before >= 3) &&
        _isInflection(found, _lettersAfter(haystack, end));
  }

  /// Whether the word at [start] describes a food, so what it ends in is none:
  /// "riska" in "vegetariska" (BUT-2692).
  static bool _saysNoFood(String haystack, int start) {
    final word = _lettersAfter(haystack, start);
    return _vegetarian.hasMatch(word) ||
        IngredientAlternatives.describesOnly(word);
  }

  /// A word that opens with the food and ends in a part of it.
  static bool _isPartOf(String haystack, int start, int end) {
    if (_lettersBefore(haystack, start) != 0) return false;
    final rest = _lettersAfter(haystack, end);
    return _partWords.contains(rest) ||
        (rest.startsWith('s') && _partWords.contains(rest.substring(1)));
  }

  /// A registry name found inside the input line.
  static bool keyIsHeadOfInput(String key, String input) {
    for (var i = input.indexOf(key); i >= 0; i = input.indexOf(key, i + 1)) {
      final end = i + key.length;
      if (_isHeadAt(input, i, end) || _isPartOf(input, i, end)) return true;
    }
    return false;
  }

  /// Where the head the input holds starts, or -1 when it holds none.
  static int headStart(String key, String input) {
    for (var i = input.indexOf(key); i >= 0; i = input.indexOf(key, i + 1)) {
      final end = i + key.length;
      if (_isHeadAt(input, i, end) || _isPartOf(input, i, end)) return i;
    }
    return -1;
  }

  /// The word of [input] whose head [key] is, or "" when it is no word's.
  static String wordAround(String key, String input) {
    final at = headStart(key, input);
    if (at < 0) return '';
    final start = at - _lettersBefore(input, at);
    return _lettersAfter(input, start);
  }

  static const _stemEndings = ['', 'er', 'ter'];

  /// Names a food written before [headStart] may have in the registry: each
  /// word's opening letters, where the rest of the word is nothing or a part
  /// of at least three letters ("jordnöts|glaserad", "valnöts|råg", but not
  /// "mal|d"), as written, without a linking s, and with a plural ending
  /// ("jordnöt" is "jordnötter").
  static Iterable<String> leadingFoodForms(String input, int headStart) sync* {
    for (var p = 0; p < headStart; p++) {
      if (!_letter.hasMatch(input[p])) continue;
      if (p > 0 && _letter.hasMatch(input[p - 1])) continue;
      final wordEnd = p + _lettersAfter(input, p).length;
      // "siktat" says how, and does not open with the fish "sik".
      if (IngredientAlternatives.describesOnly(input.substring(p, wordEnd))) {
        continue;
      }
      final limit = wordEnd < headStart ? wordEnd : headStart;
      for (var end = p + 3; end <= limit; end++) {
        final rest = wordEnd - end;
        if (rest != 0 && rest < 3) continue;
        final part = input.substring(p, end);
        final bare = part.endsWith('s') && part.length > 3
            ? part.substring(0, part.length - 1)
            : part;
        for (final base in {part, bare}) {
          for (final ending in _stemEndings) {
            yield '$base$ending';
          }
        }
      }
    }
  }

  /// The input found inside a longer registry name: it must be that name's
  /// last word and its head, so "korv" never becomes "korvbröd" or "färsk
  /// körvel" and a lone "thailändsk" never becomes "thailändsk fisksås".
  static bool inputNamesKeyHead(String input, String key) {
    // "philadelphia" is not "mjölkfri philadelphia" (BUT-2483).
    if (_freeOfWords(key) && !_freeOfWords(input)) return false;
    for (var i = key.indexOf(input); i >= 0; i = key.indexOf(input, i + 1)) {
      final end = i + input.length;
      final rest = _lettersAfter(key, end);
      // The whole name of several words, with the registry's own trailing
      // form word after it ("vegansk ost" in "vegansk ost riven").
      if (i == 0 && input.contains(' ') && key.startsWith('$input ')) {
        return true;
      }
      if (end + rest.length != key.length) continue;
      // Three letters open too many words ("mån" is no "manet"), and no
      // registry name is a definite form.
      if (input.length < 4 && const {'n', 't', 'en', 'et'}.contains(rest)) {
        continue;
      }
      // A short or generic word ending a longer name is rarely that food
      // ("och" in "brioche", "alternativ" in "sojasås alternativ"), while a
      // real head is a word of its own ("äggvitor", "rödspätta").
      // "körsbär i likör" is cherries, not liqueur.
      final wholeLastWord =
          _lettersBefore(key, i) == 0 &&
          !_notAFood.contains(input) &&
          !_preposition.hasMatch(key.substring(0, i));
      final ownWord =
          i == 0 || wholeLastWord || (input.length >= 5 && !key.contains(' '));
      if (ownWord && _isHeadAt(key, i, end)) return true;
      // A word cut short in the recipe text ("avokad", "svartpepp"); a short
      // word like "korv" is too likely to be a different food ("körvel").
      if (i == 0 && input.length >= 5 && rest.length <= 2) return true;
    }
    return false;
  }

  static bool _freeOfWords(String name) =>
      name.split(RegExp('[^a-zåäöéü]+')).any(_freeOf.hasMatch);

  /// What is left of a name when its first words go, longest first, never less
  /// than two words, each with where it starts ("almond milk" in "unsweetened
  /// almond milk").
  static Iterable<({String name, int start})> endings(String name) sync* {
    for (var i = name.indexOf(' '); i >= 0; i = name.indexOf(' ', i + 1)) {
      final rest = name.substring(i + 1);
      if (!rest.contains(' ')) return;
      yield (name: rest, start: i + 1);
    }
  }

  /// The last word of a name of several words, when it is long enough to
  /// look up on its own.
  static String? lastWord(String name) {
    final words = name
        .split(RegExp('[^a-zåäöéü]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length < 2 || words.last.length < 3) return null;
    // "vegansk ost" and "laktosfri mjölk" are not cheese and milk.
    if (words.any(_freeOf.hasMatch)) return null;
    // "bollar som du bryter i bitar" names no food at its end.
    if (_partWords.contains(words.last) || _cutParts.contains(words.last)) {
      return null;
    }
    return words.last;
  }
}
