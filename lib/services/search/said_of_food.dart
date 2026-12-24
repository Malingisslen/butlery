import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/wish_text.dart';

/// What a clause of everyday words says about a food in it (BUT-2666).
///
/// A list of plain words cannot tell "räkor för barnen" from "räkor bara för
/// pappa", since every word in both is plain. What tells them apart is what
/// the words do together, so each way is a form here, for any food. Every form
/// only asks; none reads a refusal. Pure.
class SaidOfFood {
  SaidOfFood(
    this._words, {
    required bool Function(String word) isFood,
    required bool Function(int at) isKnown,
    required bool Function(int at) isAmount,
  }) : _isFood = isFood,
       _isKnown = isKnown,
       _isAmount = isAmount;

  /// The folded words and commas of the whole text.
  final List<String> _words;
  final bool Function(String word) _isFood;
  final bool Function(int at) _isKnown;

  /// Whether the word there is a number, a day, a meal or a time.
  final bool Function(int at) _isAmount;

  /// Where the word is that keeps a food for someone else, or says what it
  /// does to someone, or null.
  int? unread() {
    for (var i = 0; i < _words.length; i++) {
      final said =
          _limits.contains(_words[i]) && _isAboutFood(i) && !_isPlainLimit(i) ||
          _exceptsFood(i) ||
          _isPassedOn(i) ||
          _isLeftTo(i) ||
          _isFor(i) ||
          _comesFrom(i) ||
          _endsInFrom(i) ||
          _words[i] == 'vet' && _has(i, 'hur') && _foodBefore(i);
      if (said) return i;
    }
    return null;
  }

  /// Whether the clause at [at] says something of a food: "kiwi svider",
  /// "tomat är otäckt", "prickar av kiwi". Its words must then all be plain,
  /// whatever the food.
  bool isSentence(int at) {
    final (start, end) = _clause(at);
    for (var i = start; i < end; i++) {
      if (!_isFood(_words[i])) continue;
      if (i + 1 < end) {
        final next = _words[i + 1];
        if (_verbs.contains(next) || _isUnknownVerb(i + 1)) {
          return true;
        }
      }
      if (_words[end - 1] == 'av' ||
          i > start + 1 && _words[i - 1] == 'av' && !_isKnown(i - 2)) {
        return true;
      }
    }
    return false;
  }

  /// A verb of now ends in "-r" ("svider"), and so do many plurals; only
  /// "-or" ("flingor") is never a verb, nor is "sur" ("körsbär, sur").
  bool _isUnknownVerb(int at) {
    final word = _words[at];
    return word.endsWith('r') &&
        !word.endsWith('or') &&
        word != 'sur' &&
        !_isKnown(at) &&
        !SearchTerms.isFiller(word);
  }

  /// "Kyckling gör vi på tisdag" does nothing to anyone.
  static bool isDoneByUs(List<String> words, int at) =>
      const {'gor', 'ger', 'far'}.contains(words[at]) &&
      at + 1 < words.length &&
      const {'vi', 'jag', 'det', 'garna'}.contains(words[at + 1]);

  /// "Bara räkor", "bara en gång", "bara på fredag" and "bara till lunch",
  /// but not "bara för pappa" or "bara jag kan äta".
  bool _isPlainLimit(int i) {
    var next = i + 1;
    if (_ends(next)) return true;
    if (_prepositions.contains(_words[next])) next++;
    if (_ends(next)) return false;
    final word = _words[next];
    if (_people.contains(word)) return false;
    if (word == 'min' || word == 'mina') return false;
    return _isAmount(next) ||
        _amounts.contains(word) ||
        PlainWords.adjectives.contains(word) ||
        PlainWords.praise.contains(word) ||
        _isFood(word) ||
        next == i + 1 && _isDish(next);
  }

  /// "Bara enkla rätter": what the search knows by meaning is no person.
  bool _isDish(int at) => PlainWords.isDescribed(_words[at]);

  /// "Räkor vi passar ikväll", "jag passar på räkorna", "räkor, jag passar".
  bool _isPassedOn(int i) =>
      _words[i] == 'passar' &&
      (i > 0 && _we.contains(_words[i - 1]) ||
          !_ends(i + 1) && _we.contains(_words[i + 1])) &&
      (_foodBefore(i) || _isAboutFood(i));

  /// "Allt men räkor", "alla rätter men räkor", "vad som helst men räkor".
  bool _exceptsFood(int i) =>
      _words[i] == 'men' &&
      i > 0 &&
      _words.sublist(i > 1 ? i - 2 : 0, i).any(_everything.contains) &&
      !_ends(i + 1) &&
      _isFood(_words[i + 1]);

  /// "Räkor kan du ta", "räkor äter mamma". A question to the app ("lax kan
  /// du föreslå") and a liking ("räkor äter mamma gärna") are not.
  bool _isLeftTo(int i) {
    if (i == 0 || !_isFood(_words[i - 1]) || _ends(i + 1)) return false;
    if (!_leaves.contains(_words[i])) return false;
    final who = _words[i + 1];
    if (!_others.contains(who)) return false;
    final (_, end) = _clause(i);
    return !_words.sublist(i, end).any(_asksOrLikes.contains);
  }

  /// "Räkor är för pappa".
  bool _isFor(int i) =>
      _words[i] == 'ar' &&
      i > 0 &&
      _isFood(_words[i - 1]) &&
      !_ends(i + 2) &&
      const {'for', 'till', 'at'}.contains(_words[i + 1]) &&
      _others.contains(_words[i + 2]);

  /// "Jag blir röd av tomat", "får feber av svamp", but not "det blir soppa av
  /// morot" or "blir sugen på".
  bool _comesFrom(int i) {
    if (_words[i] != 'av' || i == 0 || _ends(i + 1)) return false;
    if (!_isFood(_words[i + 1])) return false;
    final before = _words[i - 1];
    if (_isFood(before) || _isDish(i - 1) || _glad.contains(before)) {
      return false;
    }
    final (start, _) = _clause(i);
    return _words.sublist(start, i).any(_happens.contains);
  }

  /// "Räkor blir jag röd av".
  bool _endsInFrom(int i) {
    if (_words[i] != 'av' || !_ends(i + 1)) return false;
    final (start, _) = _clause(i);
    final said = _words.sublist(start, i);
    return said.any(_isFood) &&
        said.any(_happens.contains) &&
        !said.any(_glad.contains);
  }

  /// Whether the clause at [i] names a food, or is a short one after a clause
  /// that does: "räkor, bara mamma".
  bool _isAboutFood(int i) {
    final (start, end) = _clause(i);
    if (_words.sublist(start, end).any(_isFood)) return true;
    if (start != i || end - start > 4 || start < 2) return false;
    final (before, stop) = _clause(start - 2);
    return !_words.sublist(start, end).contains('hemma') &&
        _words.sublist(before, stop).any(_isFood);
  }

  bool _foodBefore(int i) => _words.take(i).any(_isFood);
  bool _has(int i, String word) =>
      _words.sublist(i, _clause(i).$2).contains(word);
  bool _ends(int at) => at >= _words.length || _words[at] == ',';

  (int, int) _clause(int at) {
    final end = _words.indexOf(',', at);
    return (
      at == 0 ? 0 : _words.lastIndexOf(',', at - 1) + 1,
      end < 0 ? _words.length : end,
    );
  }

  static const _limits = {'bara', 'endast', 'enbart'};
  static const _prepositions = {'pa', 'i', 'till', 'for', 'med', 'en', 'ett'};

  static const _amounts = {
    'nagot', 'nat', 'nagon', 'nagra', 'lite', 'minst', 'max', 'ca', 'par', //
    'gang', 'ganger', 'dag', 'dagar', 'ha', 'ata', 'laga', 'det', 'sa',
    'helgen', 'helg', 'helger', 'kvallen', 'ikvall', 'idag', 'vardagar',
    'vardag', 'veckan', 'personer', 'portioner', 'ugn', 'ugnen',
  };

  /// One who may eat what someone else does not.
  static const _others = {
    'du', 'dig', 'ni', 'er', 'han', 'honom', 'hon', 'henne', 'hen', 'de', //
    'dem', 'dom', 'mamma', 'pappa', 'farsan', 'morsan', 'mannen', 'frun',
    'sambon', 'sonen', 'dottern', 'mormor', 'morfar', 'farmor', 'farfar',
    'kompis', 'kompisen', 'vuxna', 'bara',
  };
  static const _we = {'vi', 'jag'};
  static const _people = {
    ..._others, 'jag', 'mig', 'vi', 'oss', 'man', 'den', 'barn', 'barnen', //
    'gaster', 'gasterna', 'familjen', 'alla', 'andra', 'stora',
  };

  static const _everything = {'allt', 'alla', 'allting', 'helst', 'varje'};
  static const _leaves = {'kan', 'ska', 'ater', 'tar'};
  static const _asksOrLikes = {
    'foresla', 'visa', 'hitta', 'tipsa', 'fixa', 'ordna', 'laga', 'ge', //
    'garna', 'alltid', 'mer', 'mest', 'ofta',
  };
  static const _happens = {'far', 'fick', 'blir', 'blev', 'bli', 'mar', 'gar'};
  static const _glad = {'glad', 'glada', 'matt', 'matta', 'sugen', 'sugna'};
  static const _verbs = {
    'ar', 'gor', 'ger', 'far', 'kan', 'brukar', 'borjar', 'blir', 'mar', //
    'gav', 'fick', 'gjorde', 'smakar',
  };

  /// How [text] is cut into the words this class reads.
  static List<String> cut(String text) => [
    for (final m in WishText.wordOrComma.allMatches(WishText.prepare(text)))
      m.group(0)!,
  ];
}
