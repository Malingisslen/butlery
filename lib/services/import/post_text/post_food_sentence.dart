import 'package:butlery/services/import/post_text/post_food_contains.dart';
import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_food_warnings.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_free_claims.dart';
import 'package:butlery/services/import/post_text/post_free_words.dart';

/// One food a post says is in the dish, and its ingredient row: "ägg",
/// "glutenfri pasta", "nötter (spår)". The food comes first, since tagging
/// reads "Innehåller rågsikt" as another food than "rågsikt".
typedef StatedFood = ({String food, String row});

/// Which foods of one sentence are stated.
///
/// The default is that every food is. A food is left out only in a denial
/// whose every word is explained: "inte", "no" or "fri från", the foods, and
/// then the end of the clause. "Innehåller inte bara jordnötter" is no such
/// denial, since "bara" is not in the form. Do not teach the form more words
/// to be rid of a row too many without asking what else the word can mean.
class PostFoodSentence {
  PostFoodSentence(String text)
    : _tokens = PostFoodTokens.of(PostFoodWords.withoutLinks(text)),
      _text = PostFoodWords.withoutLinks(text) {
    _free = PostFoodTokens.freeOf(_tokens);
    _findFoods();
    _findDenials();
  }

  final String _text;
  final List<PostFoodToken> _tokens;
  late final _words = [for (final t in _tokens) t.word];

  /// The tokens of "glutenfri" and "nut free".
  late final Set<int> _free;

  /// The foods by their first token, with the token after them.
  final _foods = <int, ({String food, int end})>{};
  final _inFood = <int>{};
  final _denied = <int>{};

  /// The rest of a clause whose denial was not explained: "not nut free".
  final _unexplained = <int>{};

  late final _claims = PostFreeClaims(
    _words,
    tokens: _tokens,
    free: _free,
    foodEnd: (i) => _foods[i]?.end,
    isSpent: _isAboutFood,
    namesMore: (i) =>
        _isAboutFood(i) &&
        _foods.keys.any((j) => j > _clauseEnd(i) && !_denied.contains(j)),
    listedClaim: _listedClaim,
  );

  /// The tokens of "nötfri" where the sentence says that it is not.
  late final Set<int> _takenBack = _claims.takenBack;

  /// The rest of a claim such as "passar nötallergiker". A claim beside words
  /// that were not explained may have a condition, and is none.
  late final _claimed = _unexplained.isEmpty
      ? PostFoodWarnings.claimsIn(_words, _inFood.contains)
      : const <int>{};

  /// Whether the foods of the sentence count also without a word such as
  /// "innehåller".
  bool get triggers =>
      _takenBack.isNotEmpty ||
      _claims.isAnsweredWithFood ||
      PostFoodWarnings.triggers(_words);

  bool get hasNegation => _words.any(PostFreeWords.isNegation);

  /// "Nötfri?" with no answer yet.
  bool get isUnanswered => _claims.isUnanswered;
  bool get isWaiting => _claims.isWaiting;
  bool get hasAside => _claims.hasAside;
  bool get isReply => _claims.isReply;
  bool get isBareClaim => _claims.isBare;

  List<StatedFood> foods() => [
    for (var i = 0; i < _tokens.length; i++)
      if (!_claimed.contains(i))
        for (final food in _statedAt(i)) (food: food, row: _rowAt(i, food)),
  ];

  String _rowAt(int i, String food) {
    final claim = _foods.containsKey(i) ? _claimAt(i) : '';
    final start = _tokens[i].end - _at(i).length;
    return '$claim$food${PostFoodContains.noteAt(_text, start)}';
  }

  List<String> _statedAt(int i) {
    final word = _at(i);
    final isDenied = _denied.contains(i) && !_takenBack.contains(i);
    if (PostFoodWarnings.isCondition(word)) {
      return isDenied && !PostFoodWarnings.isAllergy(word)
          ? const []
          : PostFoodWarnings.foodsOf(word);
    }
    if (_foods[i] case (:final food, end: _)) {
      if (isDenied) return const [];
      // "Nöt- och mjölkallergi" and "nut allergy".
      return word.endsWith('-') || PostFoodWarnings.isAllergy(_at(i + 1))
          ? PostFoodWarnings.foodsOf(food)
          : [food];
    }
    return _free.contains(i) && _takenBack.contains(i)
        ? PostFoodWarnings.foodsOf(word)
        : const [];
  }

  static final _vegan = RegExp(
    r'^(?:vegan|växtbaserad|plantbaserad|plant-based|based$)',
  );

  /// What the food at [i] is said to be made without: "glutenfri ",
  /// "vegansk ".
  String _claimAt(int i) {
    var from = i;
    while (_free.contains(from - 1) &&
        !_takenBack.contains(from - 1) &&
        !_unexplained.contains(from - 1)) {
      from--;
    }
    if (from == i &&
        _vegan.hasMatch(_at(i - 1)) &&
        !_unexplained.contains(i - 1)) {
      from--;
      if (_at(from) == 'based') return 'plant-based ';
    }
    return [for (var j = from; j < i; j++) '${_at(j)} '].join();
  }

  static final _letters = RegExp(r'^\p{L}', unicode: true);
  static final _digit = RegExp(r'^\p{N}', unicode: true);

  static bool _isLetters(String word) => _letters.hasMatch(word);

  String _at(int i) => i >= 0 && i < _tokens.length ? _tokens[i].word : '';

  void _findFoods() {
    final words = <String>[];
    final at = <int>[];
    for (final (i, token) in _tokens.indexed) {
      // A sign keeps the foods on its sides apart, but not in "salt & peppar".
      final parts = _free.contains(i) || !_isLetters(token.word)
          ? [if (token.word != '&') '|']
          : PostFoodWords.wordsOf(token.word);
      for (final part in parts) {
        words.add(part);
        at.add(i);
      }
    }
    for (final (at: first, :food) in PostFoodWords.foodsAt(words)) {
      final start = at[first];
      final end = at[first + food.split(' ').length - 1] + 1;
      final before = _foods[start];
      // "Ost-skinkpaj" is one token with two foods.
      _foods[start] = (
        food: before == null ? food : '${before.food} $food',
        end: end,
      );
      _inFood.addAll([for (var i = start; i < end; i++) i]);
    }
  }

  static const _freeFrom = {'fri', 'fria', 'fritt', 'free'};

  /// Words that make a denial after them, or a whole clause, uncertain:
  /// "nästan ingen mjölk", "check that the stock doesn't contain celery".
  static const _doubt = {
    'nästan', 'knappt', 'knappast', 'sällan', 'almost', 'nearly', 'hardly', //
    'barely', 'rarely', 'om', 'ifall', 'såvida', 'att', 'if', 'unless',
    'whether', 'check', 'sure', 'kolla', 'kontrollera', 'välj', 'choose', //
    'pick',
  };

  void _findDenials() {
    var past = 0;
    var hasDenied = false;
    var hasUnexplained = false;
    for (var i = 0; i < _tokens.length; i++) {
      final word = _at(i);
      if (i < past || !_isLetters(word)) continue;
      if (PostFoodWarnings.isNotTolerated(_words, i)) continue;
      final isDenial = _isDenial(i);
      if (!isDenial && !_doubt.contains(word)) continue;
      // "Innehåller inte mjölk utan ägg": "utan" as "but". And "without"
      // after an open "not": "can't be made, sadly, without milk".
      if (word == 'utan' && hasDenied || word == 'without' && hasUnexplained) {
        continue;
      }
      final denial = isDenial && _isPlainBefore(i) ? _denialAt(i) : null;
      if (denial == null) {
        past = _clauseEnd(i + 1);
        _unexplained.addAll([for (var j = i; j < past; j++) j]);
        hasUnexplained = true;
      } else {
        past = denial.end;
        _denied.addAll(denial.foods);
      }
      if (word != 'utan' && !_freeFrom.contains(word)) hasDenied = true;
    }
  }

  bool _isDenial(int i) =>
      PostFoodTokens.isNot(_at(i)) || PostFoodTokens.isNo(_tokens, i);

  /// "Contains no butter so it is dairy free": the "no" is about the butter.
  /// Only a word that can deny a food is, and "nej" or "sadly" cannot.
  bool _isAboutFood(int i) {
    if (!_isDenial(i)) return false;
    var j = i + 1;
    while (_between.contains(_at(j)) || PostFoodContains.isVerb(_at(j))) {
      j++;
    }
    return _foods.containsKey(j) && _listedClaim(i) == null;
  }

  /// The "gluten free" of "not dairy or gluten free". "No dairy, gluten free"
  /// is no such list.
  int? _listedClaim(int i) {
    if (PostFoodContains.isVerb(_at(i - 1))) return null;
    final joins = PostFoodTokens.isNot(_at(i)) ? _joins : _or;
    var j = i + 1;
    var isJoined = false;
    while (_foods.containsKey(j)) {
      j = _foods[j]!.end;
      if (_at(j) == ',') j++;
      isJoined = joins.contains(_at(j));
      if (isJoined) j++;
    }
    return isJoined && _free.contains(j) ? j : null;
  }

  static const _degree = {
    'helt', 'absolut', 'naturligt', 'är', 'completely', 'totally', //
    'absolutely', 'naturally', 'entirely', 'is', 'a', 'an', 'en', 'ett',
  };

  int _before(int i) {
    var j = i - 1;
    while (_degree.contains(_at(j))) {
      j--;
    }
    return j;
  }

  /// What a denial may follow. "May not contain nuts" says that it may, and
  /// "med eller utan nötter" that there may be nuts.
  static const _plain = {
    'och', 'samt', 'men', 'and', 'but', 'does', 'do', 'did', 'are', 'was', //
    'har', 'has', 'have', 'finns', 'det', 'den', 'detta', 'it', 'this', 'that',
    'which', 'made', 'gjord', 'gjort', 'gjorda', 'recept', 'receptet',
    'recipe', 'rätten', 'dish', "there's",
  };
  static const _plainNot = {
    "doesn't", "don't", "didn't", "isn't", "aren't", 'doesnt', 'dont', //
    'didnt', 'isnt', 'arent',
  };

  bool _isPlainBefore(int i) {
    final word = _at(i);
    if (_plainNot.contains(word)) return true;
    if (word == 'cannot' || word.endsWith('nt') || word.endsWith("n't")) {
      return false;
    }
    final j = _before(i);
    final before = _at(j);
    if (!_isLetters(before)) return before != '/' && !_digit.hasMatch(before);
    return _plain.contains(before) ||
        PostFoodContains.isVerb(before) ||
        _inFood.contains(j) ||
        _free.contains(j) ||
        const {'inte', 'ej'}.contains(word) &&
            (before == 'som' || before == 'kan' && !_or.contains(_at(j - 1)));
  }

  static const _between = {
    'några', 'något', 'någon', 'any', 'spår', 'trace', 'traces', 'av', //
    'of', ':',
  };
  static const _or = {'eller', 'or', 'nor'};
  static const _joins = {'och', 'samt', 'and', '&', '+', '/', ..._or};
  static const _after = {'i', 'alls', 'heller', 'either'};
  static const _wholeDish = {
    'in', 'det', 'den', 'detta', 'denna', 'här', 'receptet', 'rätten', //
    'maten', 'sig', 'it', 'this', 'that', 'the', 'here', 'recipe', 'dish',
  };

  /// "No nuts in it, only on top".
  bool _isElsewhere(int i) {
    var j = i;
    while (_at(j).isNotEmpty && !_isLetters(_at(j)) ||
        _exceptions.contains(_at(j))) {
      j++;
    }
    return const {
      'i', 'in', 'på', 'on', 'bara', 'endast', 'enbart', 'only', 'just', //
    }.contains(_at(j));
  }

  static const _ofWholeList = {
    'utan', 'without', 'varken', 'neither', ..._freeFrom, //
  };

  /// The foods of the denial that opens at [i] and the token after it, or
  /// null when a word in it is not explained.
  ({List<int> foods, int end})? _denialAt(int i) {
    var j = _freeFrom.contains(_at(i)) ? i + 2 : i + 1;
    while (_between.contains(_at(j)) || PostFoodContains.isVerb(_at(j))) {
      j++;
    }
    if (!_foods.containsKey(j) ||
        PostFoodWarnings.isAllergy(_at(j)) ||
        _listedClaim(i) != null) {
      return null;
    }

    final foods = <int>[];
    ({int count, int end})? firstComma;
    var isJoined = false;
    var isOr = false;
    while (true) {
      foods.add(j);
      j = _foods[j]!.end;
      final isComma = _at(j) == ',';
      final joiner = _at(isComma ? j + 1 : j);
      final joins = _joins.contains(joiner);
      final next = j + (isComma ? 1 : 0) + (joins ? 1 : 0);
      if (_at(next) == '?' || PostFoodWarnings.isAllergy(_at(next))) {
        return null;
      }
      // "Inga nötter och mycket ägg": the food is not next in the list.
      if (next == j || !_foods.containsKey(next)) {
        if (joins) return (foods: foods, end: j);
        break;
      }
      if (isComma) {
        // "Inga nötter eller ägg, mjölk" and "no milk, and eggs": the list
        // ended at the comma.
        if (isJoined || foods.length == 1 && joins && !_or.contains(joiner)) {
          break;
        }
        firstComma ??= (count: foods.length, end: j);
      }
      isJoined |= joins && joiner != '/';
      isOr |= _or.contains(joiner);
      j = next;
    }

    // "Innehåller soja, inga nötter, mjölk" and "Allergener: inga nötter,
    // mjölk" may go on to what is there.
    if (firstComma != null && !isOr && _isInList(i)) {
      return (foods: foods.sublist(0, firstComma.count), end: firstComma.end);
    }
    while (_after.contains(_at(j))) {
      j++;
    }
    if (const {'i', 'in'}.contains(_at(j - 1)) || _at(j) == 'in') {
      final at = j;
      while (_wholeDish.contains(_at(j))) {
        j++;
      }
      if (j > at && _isElsewhere(j)) return null;
    }
    // "No nuts, milk: yes", "inga nötter, mjölk ✅" and "no nuts, milk
    // (optional)".
    final isAnswered =
        firstComma != null && !isOr && const {'(', '['}.contains(_at(j)) ||
        const {'✅', '✔', '☑'}.contains(_at(j)) ||
        const {':', '='}.contains(_at(j)) && _isLetters(_at(j + 1)) ||
        const {'ja', 'jo', 'japp', 'yes', 'yep'}.contains(
          _tokens
              .skip(j)
              .map((t) => t.word)
              .firstWhere(_isLetters, orElse: () => ''),
        );
    return _isClauseEnd(j) && !isAnswered ? (foods: foods, end: j) : null;
  }

  bool _isInList(int i) {
    if (_at(i - 1) == ':' && !_ofWholeList.contains(_at(i))) return true;
    for (var j = i - 1; j >= 0 && !PostFoodContains.isVerb(_at(j)); j--) {
      if (_foods[j] case (
        :final food,
        end: _,
      ) when !PostFoodWarnings.isCondition(food)) {
        return true;
      }
    }
    return false;
  }

  static const _exceptions = {
    'men', 'but', 'utan', 'except', 'förutom', 'utom', 'utöver', //
  };

  bool _isClauseEnd(int i) {
    final word = _at(i);
    if (word.isEmpty || _exceptions.contains(word)) return true;
    if (word == 'apart') return _at(i + 1) == 'from';
    if (word == 'other') return _at(i + 1) == 'than';
    return !_isLetters(word) &&
        !_digit.hasMatch(word) &&
        !const {'?', '/', '&', '+'}.contains(word);
  }

  int _clauseEnd(int from) {
    var i = from;
    while (i < _tokens.length && !_isClauseEnd(i)) {
      i++;
    }
    return i;
  }
}
