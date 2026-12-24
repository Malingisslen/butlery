import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';

/// Lets a search box over names forgive a slip of the thumbs (BUT-2679).
///
/// Only when the box's own rule finds nothing: a query that is spelled right
/// gets exactly the hits it always did. It only picks among the items it is
/// given, so who or what may be listed is still the caller's rule. Pure.
class TypoSearch {
  const TypoSearch._();

  /// The [items] that meet [exact], or when none does, the ones [query] is
  /// nearest to a slip of. [texts] are the names an item is found by.
  static List<T> filter<T>(
    Iterable<T> items,
    String query, {
    required bool Function(T item) exact,
    required Iterable<String> Function(T item) texts,
  }) {
    final hits = items.where(exact).toList();
    return hits.isNotEmpty ? hits : nearest(items, query, texts);
  }

  /// The [items] fewest slips away from [query], in the order given. Every word
  /// typed has to be met.
  static List<T> nearest<T>(
    Iterable<T> items,
    String query,
    Iterable<String> Function(T item) texts,
  ) {
    final words = _words(query);
    // A no or a "-fri" word is never guessed at: the near word can mean the
    // food itself.
    if (words.isEmpty || words.any(_demand.hasMatch)) return [];
    var best = 1000;
    final found = <T>[];
    for (final item in items) {
      final tokens = [for (final text in texts(item)) ..._words(text)];
      var slips = 0;
      for (final word in words) {
        final cost = _slips(word, tokens);
        if (cost == null) {
          slips = -1;
          break;
        }
        slips += cost;
      }
      if (slips < 0 || slips > best) continue;
      if (slips < best) found.clear();
      best = slips;
      found.add(item);
    }
    return found;
  }

  static final _demand = RegExp(r'^utan$|fri(a|tt)?$');

  static final _separators = RegExp('[^a-z0-9]+');

  static List<String> _words(String text) => RecipeSearchMatcher.fold(
    text,
  ).split(_separators).where((w) => w.isNotEmpty).toList();

  /// How many slips part [word] from the nearest of [tokens], null when none is
  /// near. Under four letters everything is near something, so no slip counts.
  static int? _slips(String word, List<String> tokens) {
    if (tokens.any((t) => t.contains(word))) return 0;
    if (word.length < 4) return null;
    final most = word.length < 7 ? 1 : 2;
    int? best;
    for (final token in tokens) {
      if (!_startsAlike(word, token)) continue;
      var cost = DeniedFood.distance(word, token);
      // A long name not typed to the end yet, and slipped on the way.
      if (cost > 1 && word.length >= 5) {
        for (var end = word.length - 1; end <= word.length + 1; end++) {
          if (end >= token.length) break;
          if (DeniedFood.distance(word, token.substring(0, end)) <= 1) cost = 1;
        }
      }
      if (cost <= most && (best == null || cost < best)) best = cost;
    }
    return best;
  }

  /// The keys next to each key on a Swedish phone keyboard, folded: å and ä are
  /// read as a, ö as o, so their keys count for those letters.
  static const _nextTo = {
    'q': 'wa',
    'w': 'qeas',
    'e': 'wrsd',
    'r': 'etdf',
    't': 'ryfg',
    'y': 'tugh',
    'u': 'yihj',
    'i': 'uojk',
    'o': 'ipkl',
    'p': 'oalo',
    'a': 'qwszopl',
    's': 'awedxz',
    'd': 'serfcx',
    'f': 'drtgvc',
    'g': 'ftyhbv',
    'h': 'gyujnb',
    'j': 'huikmn',
    'k': 'jiolm',
    'l': 'kopa',
    'z': 'asx',
    'x': 'zsdc',
    'c': 'xdfv',
    'v': 'cfgb',
    'b': 'vghn',
    'n': 'bhjm',
    'm': 'njk',
  };

  /// A wrong first letter is mostly the key beside it; other words often differ
  /// there, so anything else than that, a swap or a letter too many is another
  /// word.
  static bool _startsAlike(String word, String token) =>
      word[0] == token[0] ||
      (_nextTo[word[0]]?.contains(token[0]) ?? false) ||
      word[1] == token[0];
}
