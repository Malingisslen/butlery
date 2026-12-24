import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/risk_slip.dart';
import 'package:butlery/services/search/wish_text.dart';

/// What a text that says no to something refuses, read by a few fixed forms:
///
/// - "[wish] utan / inga / inte / slipp X, Y och Z"
/// - "[someone] tål inte / äter inte / är allergisk mot X"
/// - "X nej tack", "ägg- och nötallergi"
///
/// each followed by nothing, by another of them, or by "gärna / med Z".
///
/// A no that fits none of them, or a word after it that is no known food,
/// makes the whole text [unclear]. That is the point: Swedish has more ways to
/// say no than can be listed, and guessing which food one of them is about
/// ended in offering the refused food. Do not add leniency here; add a form,
/// with its cases in `typed_wish_test.dart`. Pure.
class RefusalReader {
  RefusalReader._(this._lexicon, this._text, this._hyphened)
    : _nouns = DeniedFood.allergenNouns(_lexicon) {
    var comma = false;
    for (final m in WishText.wordOrComma.allMatches(_text)) {
      if (m.group(0) == ',') {
        comma = true;
        continue;
      }
      _tokens.add(_Token(m.group(0)!, comma));
      comma = false;
    }
  }

  final Lexicon _lexicon;
  final String _text;
  final Set<String> _hyphened;
  final Map<String, String> _nouns;
  late final _slip = RiskSlip(_lexicon);
  final List<_Token> _tokens = [];

  /// The refused words, folded.
  final Set<String> foods = {};
  final Set<String> allergens = {};

  final List<_Token> _wish = [];

  /// Where in [_wish] the words after the latest refusal start.
  int _sinceRefusal = 0;

  /// The words that could not be read for certain, or null.
  String? unclear;

  /// The text with the refusals taken out: what is left to wish for.
  String get wish {
    final buffer = StringBuffer();
    for (final token in _wish) {
      if (buffer.isNotEmpty) buffer.write(token.afterComma ? ', ' : ' ');
      buffer.write(token.raw);
      if (_hyphened.contains(token.word)) buffer.write('-');
    }
    return buffer.toString();
  }

  /// Whether [text] holds any word that says no, readable or not.
  static bool isIn(String text, Lexicon lexicon) => WishText.tokens(
    WishText.prepareNo(text),
  ).any((t) => _saysNo(t, WishText.fold(t), lexicon));

  /// Whether the folded [word] says no by itself.
  static bool isNo(String word, Lexicon lexicon) =>
      _saysNo(word, word, lexicon);

  static RefusalReader read(String text, Lexicon lexicon) => RefusalReader._(
    lexicon,
    WishText.prepareNo(text),
    WishText.hyphened(text),
  ).._read();

  void _read() {
    var i = 0;
    var segment = 0;
    while (i < _tokens.length && unclear == null) {
      final opinion = _opinionAt(i);
      if (opinion > 0) {
        i += opinion;
        continue;
      }
      final next = _refusalAt(i, segment);
      if (next == null) {
        if (_isNo(i)) {
          unclear = _phrase(i);
          return;
        }
        _wish.add(_tokens[i]);
        i++;
        if (i < _tokens.length && _tokens[i].afterComma) segment = _wish.length;
        continue;
      }
      if (unclear != null) return;
      i = _afterRefusal(next.end, plainNo: next.plain, held: next.held);
      segment = _wish.length;
      _sinceRefusal = segment;
    }
    if (unclear == null) _checkWish();
  }

  /// How many words at [i] only say how a wished food is not to be: "fisk som
  /// inte är torr", "räkor som inte är för dyra".
  int _opinionAt(int i) {
    if (_wish.isEmpty || !_isFood(_wish.last.word) || _comma(i)) return 0;
    for (final no in const ['inte', 'ej']) {
      if (!_matches(i, ['som', no, 'ar'])) continue;
      final at = const {'for', 'sa'}.contains(_word(i + 3)) ? i + 4 : i + 3;
      final ends = at + 1 >= _tokens.length || _comma(at + 1);
      if (ends && !_comma(at) && RefusalWords.opinions.contains(_word(at))) {
        return at + 1 - i;
      }
    }
    return 0;
  }

  /// The refusal that starts at [i], or null. Its foods are kept.
  _Refusal? _refusalAt(int i, int segment) {
    final startsHere = _wish.length == segment || _tokens[i].afterComma;
    if (startsHere) {
      final list = _foodsFrom(i);
      final said = _saidAfter(list, i);
      if (said > 0) {
        // "räkor, tofu, lök nej tack" may refuse all three.
        final before = _wish.skip(_sinceRefusal);
        if (before.any((t) => !_isAttributeWord(t))) {
          unclear = _phrase(i);
          return _Refusal(i);
        }
        _deny(list.words);
        return _Refusal(list.end + said);
      }
    }
    if (allergyCompoundKey(_tokens[i].raw, _lexicon) case final key?) {
      allergens.add(key);
      _denyListedBefore();
      return _Refusal(i + 1);
    }
    for (final form in RefusalWords.forms) {
      if (!_matches(i, form.words)) continue;
      // "tofu nej räkor" may say no to either of them.
      if (form.words.first == 'nej' && !startsHere) break;
      var from = i + form.words.length;
      if (form.isAboutSomeone && !_dropSomeone(segment)) return _Refusal(i);
      if (form.plain && _matches(from, const ['som', 'helst'])) from += 2;
      final held =
          _word(from) == 'med' &&
          RefusalWords.holders.contains(form.words.last);
      if (held) from++;
      if (from < _tokens.length && _comma(from)) break;
      // Only "utan" is always about what follows, so only after it may the
      // food still be being typed: "tofu nej" and "lax inte" refuse the first.
      final isUtan = form.words.last == 'utan';
      final list = _foodsFrom(from, mayBeTyped: isUtan);
      if (list.end == from) {
        // "wok utan" is a text being typed, "räkor utan" may be a refusal.
        final typing =
            isUtan && from >= _tokens.length - 1 && _lastIsOneLetter(from);
        if (!typing || _wish.any((t) => _allergen(t.word) != null)) break;
        return _Refusal(_tokens.length);
      }
      _deny(list.words);
      return _Refusal(
        list.end,
        // "utan sås med räkor" is about a sauce with shrimps in it.
        plain: isUtan && _allergen(list.words.last) != null,
        held: held,
      );
    }
    return null;
  }

  /// How many words after the foods of [list] refuse them: "räkor nej tack".
  int _saidAfter(_Foods list, int from) {
    if (list.end == from || _comma(list.end)) return 0;
    for (final words in RefusalWords.afterForms) {
      final end = list.end + words.length;
      if (_matches(list.end, words) &&
          (end == _tokens.length || _comma(end) || _word(end) == 'men')) {
        return words.length;
      }
    }
    return 0;
  }

  bool _lastIsOneLetter(int from) =>
      from >= _tokens.length || _tokens[from].word.length == 1;

  /// Known foods from [i] in a row: "nötter", "ägg, mjölk och räkor".
  /// [mayBeTyped] lets the last word of the text be the start of a food.
  _Foods _foodsFrom(int i, {bool mayBeTyped = false}) {
    final words = <String>[];
    var end = i;
    var at = i;
    while (at < _tokens.length) {
      var length = _foodLength(at);
      if (length == 0 && mayBeTyped && _isTyped(at)) length = 1;
      if (length == 0) break;
      for (var k = 0; k < length; k++) {
        words.add(_tokens[at + k].word);
      }
      end = at + length;
      final joined = RefusalWords.joiners.contains(_word(end)) && !_comma(end);
      if (!joined && !(end < _tokens.length && _comma(end))) break;
      at = joined ? end + 1 : end;
      if (joined && RefusalWords.joinedNo.contains(_word(at))) break;
    }
    return _Foods(words, end);
  }

  int _foodLength(int at) {
    for (var length = 3; length > 0; length--) {
      if (at + length > _tokens.length) continue;
      final row = _tokens.sublist(at, at + length);
      if (row.skip(1).any((t) => t.afterComma)) continue;
      if (length == 1) {
        final (:raw, :word) = (raw: row.first.raw, word: row.first.word);
        if (looksLikeAllergyWord(raw) || RefusalWords.fillers.contains(word)) {
          return 0;
        }
        return _isFood(word) ? 1 : 0;
      }
      if (RefusalWords.known.contains(row.map((t) => t.word).join(' '))) {
        return length;
      }
    }
    return 0;
  }

  /// "wok utan nöt": every food the word may become is refused. Not beside a
  /// wished allergen food, since "räkor vill ingen ha" ends the same way.
  bool _isTyped(int at) {
    final word = _tokens[at].word;
    if (at != _tokens.length - 1 || word.length < 2) return false;
    if (RefusalWords.fillers.contains(word)) return false;
    if (RefusalWords.endings.contains(word)) return false;
    if (_wish.any((t) => _allergen(t.word) != null)) {
      return false;
    }
    return _nouns.keys.any((n) => n.startsWith(word)) ||
        RefusalWords.known.any((k) => k.startsWith(word));
  }

  void _deny(List<String> words) {
    for (final word in words) {
      foods.add(word);
      final allergen = _allergen(word);
      if (allergen != null) {
        allergens.add(allergen);
        continue;
      }
      // "utan mjokl": the food it slipped from is kept out as well.
      for (final food in _slip.near(word)) {
        foods.add(food);
        allergens.addAll([?_allergen(food)]);
      }
      if (_isFood(word)) continue;
      for (final e in _nouns.entries) {
        if (e.key.startsWith(word)) allergens.add(e.value);
      }
      // "utan glutin" may be the start of "glutinris", and a slip as well.
      allergens.addAll(DeniedFood.slipsOf(word, _nouns));
    }
  }

  /// "ägg- och nötallergi" is about the eggs too. Any other word the list goes
  /// on with, as in "räkor, ägg- och nötallergi", may be refused or wished for.
  void _denyListedBefore() {
    var goesOn = false;
    while (_wish.length > _sinceRefusal) {
      final listed = _wish.last;
      if (RefusalWords.joiners.contains(listed.word)) {
        goesOn = true;
      } else if (_hyphened.contains(listed.word)) {
        _deny([listed.word]);
        goesOn = listed.afterComma;
      } else {
        break;
      }
      _wish.removeLast();
    }
    final before = _wish.skip(_sinceRefusal);
    if (goesOn && before.any((t) => !_isAttributeWord(t))) {
      unclear = _wish.last.raw;
    }
  }

  /// Takes "sonen är" out of the wish in "fisk, sonen är allergisk mot ägg".
  /// False, and [unclear], when a food stands where the person should.
  bool _dropSomeone(int segment) {
    var from = _wish.length;
    while (from > segment &&
        _wish[from - 1].word != 'men' &&
        !_wish[from - 1].afterComma) {
      from--;
    }
    if (from > segment && _wish[from - 1].word != 'men') from--;
    final someone = _wish.sublist(from);
    final food = someone.where((t) => _isFood(t.word)).firstOrNull;
    if (food != null || someone.length > 5) {
      unclear = (food ?? someone.last).raw;
      return false;
    }
    _wish.removeRange(from, _wish.length);
    return true;
  }

  /// Reads what may follow a refusal from [i], and gives where to go on.
  int _afterRefusal(int i, {required bool plainNo, required bool held}) {
    var at = i;
    while (at < _tokens.length) {
      final comma = _comma(at);
      if (RefusalWords.endings.contains(_word(at)) ||
          RefusalWords.afterNo.contains(_word(at)) && !comma) {
        at++;
        continue;
      }
      if (_isAttribute(at)) {
        _wish.add(_tokens[at]);
        at++;
        continue;
      }
      final joined = RefusalWords.joiners.contains(_word(at)) && !comma;
      if (_startsRefusal(joined ? at + 1 : at, comma || joined)) {
        return joined ? at + 1 : at;
      }
      if (plainNo && !comma && at == i && _isWishedDish(at)) {
        _wish.add(_Token(_tokens[at].raw, true));
        return at + 1;
      }
      // "utan nötter med fisk", ", gärna fisk", " men med fisk".
      var marker = at;
      while (RefusalWords.markers.contains(_word(marker))) {
        marker++;
      }
      final onlyMed = marker == at + 1 && _word(at) == 'med';
      // "men räkor" and "men också räkor" may go on with the no.
      final onlyMen = marker == at + 1 && _word(at) == 'men';
      final wished =
          marker > at &&
          marker < _tokens.length &&
          !_comma(marker) &&
          !onlyMen &&
          !RefusalWords.additions.contains(_word(marker));
      // "helst inga räkor".
      if (wished && _isNo(marker)) {
        if (_startsRefusal(marker, true)) return marker;
        unclear = _phrase(marker);
        return marker;
      }
      if (wished && !(onlyMed && (held || !(comma || plainNo)))) {
        // A comma keeps the wish apart from what was said before the no.
        _wish.add(_Token(_tokens[marker].raw, true));
        return marker + 1;
      }
      unclear = _phrase(at);
      return at;
    }
    return at;
  }

  /// "Utan nötter pasta", or with a day after it. Any other word may be one
  /// more food that is refused: "utan nötter pasta med tahini".
  bool _isWishedDish(int at) {
    if (_wish.isNotEmpty || !RefusalWords.dishes.contains(_word(at))) {
      return false;
    }
    return at + 1 == _tokens.length ||
        at + 3 == _tokens.length &&
            _word(at + 1) == 'pa' &&
            !_comma(at + 1) &&
            _lexicon
                .of(LexiconCategory.dayNames)
                .containsKey(_tokens[at + 2].raw);
  }

  /// Whether a new refusal starts at [i], perhaps with who it is about.
  bool _startsRefusal(int i, bool apart) {
    if (!apart || i >= _tokens.length) return false;
    final list = _foodsFrom(i);
    if (_saidAfter(list, i) > 0) return true;
    for (var k = i; k < _tokens.length && k < i + 5; k++) {
      if (k > i && _comma(k)) return false;
      if (allergyCompoundKey(_tokens[k].raw, _lexicon) != null) return true;
      for (final form in RefusalWords.forms) {
        if (_matches(k, form.words) && (k == i || form.isAboutSomeone)) {
          return true;
        }
      }
      if (_isNo(k) || _isFood(_tokens[k].word)) return false;
    }
    return false;
  }

  /// A refusal without a no word stands after the food ("räkor ger magont"),
  /// so an allergen food in the wish may only be followed by more food, by
  /// "i ugn" and the like, or by a time or a diet.
  void _checkWish() {
    for (var i = 0; i < _wish.length; i++) {
      if (_allergen(_wish[i].word) == null) continue;
      for (var k = i + 1; k < _wish.length && !_wish[k].afterComma; k++) {
        final word = _wish[k].word;
        final afterPlace = RefusalWords.places.contains(_wish[k - 1].word);
        if (RefusalWords.places.contains(word) ||
            RefusalWords.joiners.contains(word) ||
            word == 'men' ||
            RefusalWords.endings.contains(word) ||
            _isFood(word) ||
            afterPlace ||
            _isAttributeWord(_wish[k])) {
          continue;
        }
        unclear = _wish[i].raw;
        return;
      }
    }
  }

  bool _isAttribute(int at) => !_isNo(at) && _isAttributeWord(_tokens[at]);

  bool _isAttributeWord(_Token token) =>
      WishText.isTimeWord(token.word) ||
      allergenFreeKey(token.raw, _lexicon) != null ||
      RefusalWords.diets.any(token.word.startsWith);

  bool _isNo(int at) => _saysNo(_tokens[at].raw, _tokens[at].word, _lexicon);

  static bool _saysNo(String raw, String word, Lexicon lexicon) =>
      RefusalWords.noWords.contains(word) ||
      RefusalWords.noStarts.any(word.startsWith) ||
      RefusalWords.endsInNo(word, lexicon) ||
      word.contains('allerg') ||
      word.contains('intoler') ||
      word.contains('kanslig') ||
      allergyCompoundKey(raw, lexicon) != null ||
      lexicon
          .of(LexiconCategory.negationWords)
          .keys
          .any((no) => WishText.fold(no) == word);

  String _phrase(int at) {
    final to = at + 1 < _tokens.length && !_comma(at + 1) ? at + 2 : at + 1;
    // "tofu nej tack": the food it is about says more than the no alone.
    final from = at > 0 && _word(at) == 'nej' ? at - 1 : at;
    return _tokens.sublist(from, to).map((t) => t.raw).join(' ');
  }

  bool _matches(int at, List<String> words) {
    if (at + words.length > _tokens.length) return false;
    for (var k = 0; k < words.length; k++) {
      if (_tokens[at + k].word != words[k] || (k > 0 && _comma(at + k))) {
        return false;
      }
    }
    return true;
  }

  String? _word(int at) => at < _tokens.length ? _tokens[at].word : null;
  bool _comma(int at) => at < _tokens.length && _tokens[at].afterComma;
  String? _allergen(String word) => DeniedFood.allergenOf(word, _nouns);

  bool _isFood(String word) => RefusalWords.isFood(word, _nouns);
}

class _Token {
  const _Token._(this.raw, this.word, this.afterComma);
  factory _Token(String raw, bool afterComma) =>
      _Token._(raw, WishText.fold(raw), afterComma);

  /// As typed, in lower case.
  final String raw;

  /// Folded to plain letters.
  final String word;
  final bool afterComma;
}

class _Foods {
  const _Foods(this.words, this.end);
  final List<String> words;
  final int end;
}

class _Refusal {
  const _Refusal(this.end, {this.plain = false, this.held = false});
  final int end;

  /// Said with "utan", so "med" right after it starts a wish.
  final bool plain;
  final bool held;
}
