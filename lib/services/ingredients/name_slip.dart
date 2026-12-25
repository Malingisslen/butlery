import 'package:butlery/services/ingredients/words_near_food.dart';
import 'package:butlery/utils/text/likely_slip.dart';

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
        if (isLikelySlip(word, name)) name,
    ];
    // Two letters in the wrong order say more than a letter too many: "mjökl"
    // is "mjölk", though "mjöl" is as near.
    final swapped = near.where((name) => isSwappedSlip(word, name)).toList();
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
}
