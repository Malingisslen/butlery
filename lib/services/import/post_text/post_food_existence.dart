import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_published_words.dart';

/// Whether a sentence says that something is there: "det finns nötter i",
/// "there are eggs", "den har ägg i sig".
///
/// Every food in it then counts. The one exception is what a recipe, video,
/// book, blog or link is about, when that is the thing that exists: "receptet
/// på pasta finns på bloggen", "there is a video about bread". It covers that
/// phrase and nothing after it, so "det finns länk i bio och nötter i kakan"
/// tells of nuts.
class PostFoodExistence {
  PostFoodExistence._(this._words) {
    final parts = <String>[];
    final at = <int>[];
    for (final (i, word) in _words.indexed) {
      // The sign keeps "glutenfria" and what it is no name for apart.
      final isFree =
          PostFoodTokens.freeEnding.hasMatch(word) || _at(i + 1) == 'free';
      for (final part in isFree ? const ['|'] : PostFoodWords.wordsOf(word)) {
        parts.add(part);
        at.add(i);
      }
    }
    for (final (at: first, :food) in PostFoodWords.foodsAt(parts)) {
      final last = first + food.split(' ').length - 1;
      _foods.addAll([for (var i = at[first]; i <= at[last]; i++) i]);
    }
    // "Brödrecept" is a recipe.
    _foods.removeAll([
      for (final i in _foods)
        if (PostPublishedWords.isAt(_words, i, _foods.contains)) i,
    ]);
  }

  final List<String> _words;

  /// The tokens that are part of a food.
  final _foods = <int>{};

  String _at(int i) => i >= 0 && i < _words.length ? _words[i] : '';

  static final _hasIn = RegExp(
    r'(?<!\S)(?:har|hade|has|have|had|got) (?:.* )?'
    r'(?:i sig|i de[nt]|in (?:it|them|there|this)|i(?= \W|$))(?!\S)',
  );

  static bool states(List<String> words) =>
      PostFoodExistence._(words)._states();

  bool _states() {
    if (_hasIn.hasMatch(_words.join(' ')) || _dishHas()) return true;
    var isThere = false;
    var isPublished = false;
    final covered = <int>{};
    for (var i = 0; i < _words.length; i++) {
      final verb = _verbAt(i);
      if (verb == null) continue;
      isThere = true;
      final head = _headOf(i, verb);
      if (head == null) continue;
      isPublished = true;
      _cover(head, i, verb, covered);
    }
    return isThere &&
        (_foods.isEmpty ? !isPublished : !covered.containsAll(_foods));
  }

  static final _word = RegExp(r'^[\p{L}\p{N}]', unicode: true);
  bool _isWord(int i) => _word.hasMatch(_at(i));

  static const _is = {'is', 'are', 'was', 'were', 'be', "isn't", "aren't"};

  /// The index of the verb of the existence word that starts at [i].
  int? _verbAt(int i) {
    if (const {
      'finns', 'finnas', 'fanns', "there's", 'theres', //
    }.contains(_at(i))) {
      return i;
    }
    if (_at(i) != 'there') return null;
    return [i + 1, i + 2, i + 3].where((j) => _is.contains(_at(j))).firstOrNull;
  }

  /// "The recipe in my book has nuts": the dish. "Receptet på pasta har jag
  /// på bloggen" is about the writer.
  bool _dishHas() {
    for (var i = 0; i < _words.length; i++) {
      if (!PostPublishedWords.isRecipe(_at(i))) continue;
      for (var j = i + 1; j <= i + 12 && !'.!?'.contains(_at(j)); j++) {
        if (_verbAt(j) != null) break;
        if (const {'har', 'hade', 'has', 'have', 'had'}.contains(_at(j)) &&
            ![_at(j - 1), _at(j + 1)].any(_writers.contains)) {
          return true;
        }
      }
    }
    return false;
  }

  static const _writers = {'jag', 'vi', 'du', 'ni', 'we', 'you', "i've"};

  /// The published thing that exists by the verb at [verb], or null when it
  /// is something else.
  int? _headOf(int start, int verb) {
    var from = start;
    while (from > 0 && !_startsClause(from - 1)) {
      from--;
    }
    // "Där det finns nötter" and "there are": the thing comes after.
    if (!_at(start).startsWith('there') && _at(start - 1) != 'det') {
      for (var i = from; i < start; i++) {
        if (PostPublishedWords.isAt(_words, i, _foods.contains)) {
          if (!_isPlace(i, from)) return i;
        } else if (_foods.contains(i)) {
          return null;
        }
      }
    }
    for (var i = verb + 1; _isWord(i); i++) {
      if (PostPublishedWords.isAt(_words, i, _foods.contains)) {
        if (!_isPlace(i, verb + 1)) return i;
      } else if (_foods.contains(i) && _adjunctHead(i) == null) {
        return null;
      }
    }
    return null;
  }

  bool _startsClause(int i) =>
      _clauses.contains(_at(i)) ||
      const {'men', 'but'}.contains(_at(i)) ||
      // "Se videon och nötter finns i", but not "recept på bröd och pasta".
      (const {'och', 'and'}.contains(_at(i)) || !_isWord(i)) &&
          !(_joins.contains(_at(i)) && _foods.contains(i - 1));

  static const _clauses = {
    'att', 'that', 'which', 'som', 'där', 'where', 'så', 'so', 'eftersom', //
    'because', 'when', 'när', 'while', 'medan', 'if',
  };

  static const _places = {
    'i', 'in', 'på', 'on', 'från', 'from', 'om', 'about', 'till', 'to', //
    'under', 'enligt', 'per',
  };

  /// "I receptet", "in my new book": where, and not what.
  bool _isPlace(int i, int from) => [
    i - 1,
    i - 2,
    i - 3,
  ].any((j) => j >= from && _places.contains(_at(j)));

  /// Words that tell what a recipe is about.
  static const _topics = {
    'på', 'om', 'med', 'till', 'för', 'av', 'utan', 'on', 'about', 'with', //
    'to', 'for', 'of', 'without', 'using',
  };

  /// Adds the foods the thing at [head] is about.
  void _cover(int head, int start, int verb, Set<int> covered) {
    var from = head;
    while (_adjunctHead(from - 1) != null) {
      covered.add(--from);
    }
    // How many more words a "med" or "about" reaches.
    var reach = 0;
    var i = head + 1;
    while (i < _words.length) {
      if (i >= start && i <= verb) {
        reach = 0;
        i++;
      } else if (PostPublishedWords.isAt(_words, i, _foods.contains)) {
        reach = 0;
        i++;
      } else if (_adjunctHead(i) != null) {
        covered.add(i++);
      } else if (_foods.contains(i)) {
        if (reach == 0) return;
        final end = _foodEnd(i);
        final next = _afterList(end, start, verb) ?? end;
        if (next == end && _isInDish(end)) return;
        covered.addAll([
          for (var j = i; j < next; j++)
            if (_foods.contains(j)) j,
        ]);
        reach = 0;
        i = next;
      } else if (_stops.contains(_at(i)) || !_isWord(i)) {
        final next = _nextPublished(i + 1);
        if (next == null) return;
        reach = 0;
        i = next;
      } else {
        reach = _topics.contains(_at(i)) ? 5 : (reach > 0 ? reach - 1 : 0);
        i++;
      }
    }
  }

  static const _joins = {'och', 'and', 'samt', 'plus', 'eller', 'or', '&', ','};
  static const _stops = {
    ..._joins, ..._clauses, 'men', 'but', 'utom', 'except', 'bredvid', //
    'intill',
    'beside',
    'next',
    'near',
    'alongside',
    'adding',
    'add',
    'adds',
    'tillsätter',
    'lägger',
  };

  int _foodEnd(int i) {
    var end = i + 1;
    // "Peanut butter" may be two known foods. "Almonds" ends its phrase.
    while (_foods.contains(end) && !_at(end - 1).endsWith('s')) {
      end++;
    }
    return end;
  }

  /// "Almonds in it", "nötter i kakan": in the dish, where "lax i ugn" is not.
  bool _isInDish(int i) {
    if (!const {'i', 'in'}.contains(_at(i))) return false;
    final where = _at(i + 1);
    return !_isTail(i) &&
        (!_isWord(i + 1) ||
            _foods.contains(i + 1) ||
            const {
              'it', 'them', 'there', 'the', 'this', 'every', 'each', 'den', //
              'det', 'här', 'denna', 'detta', 'varje', 'both', 'my', 'min',
            }.contains(where) ||
            RegExp(r'\p{L}{2}(?:en|et|an|na)$', unicode: true).hasMatch(where));
  }

  /// "På bloggen", "in my new book". A recipe is the dish and no place.
  bool _isTail(int i) {
    if (!const {'på', 'i', 'in', 'on', 'from', 'från'}.contains(_at(i))) {
      return false;
    }
    for (var j = i + 1; j <= i + 3 && _isWord(j); j++) {
      if (_places.contains(_at(j)) || _foods.contains(j)) return false;
      if (PostPublishedWords.isAt(_words, j, _foods.contains)) {
        return !PostPublishedWords.isRecipe(_at(j));
      }
    }
    return false;
  }

  /// Where a list of foods from [i] ends, when what follows shows that it
  /// belongs to the recipe: "(chicken), rice and beans in my book". Without
  /// that, "recept på pasta och nötter i kakan" may tell of nuts.
  int? _afterList(int i, int start, int verb) {
    var end = i;
    var isJoined = false;
    while (_joins.contains(_at(end))) {
      var next = end;
      while (_joins.contains(_at(next))) {
        isJoined |= _at(next) != ',';
        next++;
      }
      if (!_foods.contains(next)) return null;
      end = _foodEnd(next);
    }
    if (!isJoined) return null;
    if (_isTail(end)) return end;
    if (end != start) return null;
    // "Recept på bröd och pasta finns på bloggen".
    for (var j = verb + 1; _isWord(j); j++) {
      if (_foods.contains(j)) return null;
    }
    return end;
  }

  /// "Ett recept och en video om bröd": the second published thing.
  int? _nextPublished(int from) {
    var i = from;
    while (_determiners.contains(_at(i)) && i < from + 3) {
      i++;
    }
    return PostPublishedWords.isAt(_words, i, _foods.contains) ||
            _adjunctHead(i) != null
        ? i
        : null;
  }

  static const _determiners = {
    'a', 'an', 'the', 'my', 'our', 'more', 'new', 'en', 'ett', 'min', 'mina', //
    'mitt', 'fler', 'nya', 'ny', 'även', 'also',
  };

  static final _head = RegExp(r'^(?:recipes?|videos?|books?|blogs?)$');
  static const _bakes = {
    'cookie', 'cake', 'pie', 'soup', 'salad', 'muffin', 'pancake', 'bun', //
    'roll', 'bar', 'toast', 'sandwich', 'smoothie', 'stew',
  };
  static const _one = {'a', 'an', 'the', 'my', 'our', 'this', 'another'};

  /// The "recipes" of "chocolate recipes" and "a peanut butter cookie recipe"
  /// for a word before it. Swedish writes it as one word, and "there is sesame
  /// recipe below" and "there are peanuts video below" only lack their comma.
  int? _adjunctHead(int i) {
    var j = i;
    while (_bakes.contains(_at(j)) || _foods.contains(j)) {
      j++;
    }
    if (j == i || !_head.hasMatch(_at(j)) || _at(j - 1).endsWith('s')) {
      return null;
    }
    var from = i;
    while (_isWord(from - 1) && from > j - 6) {
      from--;
    }
    return _at(j).endsWith('s') || _words.sublist(from, i).any(_one.contains)
        ? j
        : null;
  }
}
