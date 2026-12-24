import 'package:butlery/services/ingredients/words_near_food.dart';
import 'package:butlery/utils/text/one_slip.dart';

/// The name of an ingredient a typed word is one slip of the thumbs, or one
/// usual spelling mistake, away from: "mjökl" is "mjölk". Pure: no I/O.
///
/// It answers for one clear name or not at all, since the shopping list
/// writes the answer without asking first.
class NameSlip {
  /// [known] are the names a slip may be corrected to, [own] what the person
  /// has written before, which is never a slip.
  NameSlip({
    required Iterable<String> known,
    Iterable<String> own = const [],
  }) : _known = {
         for (final name in known.followedBy(householdGoods)) _clean(name),
       }..removeAll(misspelledNames),
       _own = {for (final name in own) _clean(name)};

  final Set<String> _known;
  final Set<String> _own;

  /// The name meant by [typed], lowercased, or null when it is no clear slip.
  String? correct(String typed) {
    final word = _clean(typed);
    if (word.length < _shortest ||
        _known.contains(word) ||
        _own.contains(word) ||
        wordsNearFood.contains(word)) {
      return null;
    }
    final near = [
      for (final name in _known)
        if (isOneSlip(word, name) && _isLikely(word, name)) name,
    ];
    // Two letters in the wrong order say more than a letter too many: "mjökl"
    // is "mjölk", though "mjöl" is as near.
    final swapped = near.where((name) => _isSwapped(word, name)).toList();
    String? found;
    for (final name in swapped.length == 1 ? swapped : near) {
      // "mjöll" can be "mjöl" as well as "mjölk".
      if (found != null || name.length <= _shortest) return null;
      found = name;
    }
    return found;
  }

  /// [text] with its slip put right and a capital first, as the shopping list
  /// writes names, or null when there is none.
  String? correctItem(String text) {
    final whole = _clean(text);
    if (_known.contains(whole) || _own.contains(whole)) return null;
    var fixed = correct(text);
    if (fixed == null) {
      final slip = wordIn(text);
      if (slip == null) return null;
      fixed = text
          .replaceRange(slip.at, slip.at + slip.typed.length, slip.name)
          .trim();
    }
    return fixed[0].toUpperCase() + fixed.substring(1);
  }

  /// The one word in [text] that is a clear slip, with the name meant: "mjökl"
  /// in "2 dl mjökl", and where it starts. Null when there is none, or more
  /// than one.
  ({int at, String typed, String name})? wordIn(String text) {
    ({int at, String typed, String name})? found;
    for (final match in _word.allMatches(text)) {
      final typed = match[0]!;
      final name = correct(typed);
      if (name == null) continue;
      if (found != null) return null;
      found = (at: match.start, typed: typed, name: name);
    }
    return found;
  }

  static final _word = RegExp('[A-Za-zÅÄÖÉÈåäöéè-]+');

  /// "sma" and "ris" lie one letter from half the language.
  static const _shortest = 4;

  static String _clean(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Whether the one difference between [word] and [name] is one that thumbs
  /// or spelling make, and not another form of the word.
  static bool _isLikely(String word, String name) {
    var at = 0;
    while (at < word.length && at < name.length && word[at] == name[at]) {
      at++;
    }
    if (word.length > name.length) return _isExtra(word, at);
    if (word.length < name.length) {
      // "grönsallad" is as right as "grön sallad".
      return at < word.length && !' -'.contains(name[at]);
    }
    final rest = at + 1;
    if (word.substring(rest) != name.substring(rest)) return true; // Swapped.
    if (rest == word.length && _endings.contains(word[at])) {
      return name[at] == 'é';
    }
    return _isBeside(word[at], name[at]) || _soundsAs(word[at], name[at]);
  }

  /// A letter that slipped in is the one before it again, or a key beside a
  /// neighbour in the word.
  static bool _isExtra(String word, int at) {
    final letter = word[at];
    if (at == word.length - 1) {
      return letter == word[at - 1] ||
          !_endings.contains(letter) && _isBeside(letter, word[at - 1]);
    }
    return at > 0 &&
            (letter == word[at - 1] || _isBeside(letter, word[at - 1])) ||
        _isBeside(letter, word[at + 1]);
  }

  /// The letters Swedish words are inflected with: "äpplen" is no slip.
  static const _endings = 'aenrst';

  static const _rows = ['qwertyuiopå', 'asdfghjklöä', 'zxcvbnm'];

  static bool _isSwapped(String word, String name) {
    if (word.length != name.length) return false;
    final letters = word.split('')..sort();
    return letters.join() == (name.split('')..sort()).join();
  }

  static bool _isBeside(String a, String b) {
    final (rowA, colA) = _place(a);
    final (rowB, colB) = _place(b);
    if (rowA < 0 || rowB < 0) return false;
    // Each row sits half a key to the right of the one above.
    final across = (colA + rowA * 0.5 - colB - rowB * 0.5).abs();
    return (rowA - rowB).abs() <= 1 && across <= 1;
  }

  static (int, int) _place(String letter) {
    for (var row = 0; row < _rows.length; row++) {
      final column = _rows[row].indexOf(letter);
      if (column >= 0) return (row, column);
    }
    return (-1, -1);
  }

  static bool _soundsAs(String a, String b) =>
      _sounds.any((letters) => letters.contains(a) && letters.contains(b));

  static const _sounds = [
    'ck', 'cs', 'sz', 'ij', 'iy', 'yu', 'gj', 'vw', 'oå', 'eä', 'aåä', 'oö', //
    'eé',
  ];
}
