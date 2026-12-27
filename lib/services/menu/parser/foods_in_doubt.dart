/// Which foods a no in the week's wish is about, when the wish names more of
/// them than the app asks about (BUT-2750). "Ägg och fisk är bannlysta" is one
/// no to two foods, and a question that names only the fish loses the eggs.
///
/// This only adds questions and never reads a refusal. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/refusal_reader.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/wish_text.dart';

part 'wish_foods.dart';

/// Adds a doubt for each food of [text] that stands
///
/// - in one list with a food that is refused or asked about,
/// - in the list an allergy or "-fri" word ends: "ägg- och nötallergi",
/// - after a refused food with an "also" of its own: "ägg också",
/// - beside an allergy word or a no that names no food: "ägg, fisk: allergi",
/// - before a "fritt" or "free" of its own: "socker fritt",
///
/// and is neither kept out nor asked about.
void addFoodsInDoubt(
  String text,
  Lexicon lexicon,
  List<AllergyDoubt> doubts, {
  required Set<String> keptOut,
  required Set<String> leftOut,
}) => _FoodsInDoubt(text, lexicon, doubts, keptOut, leftOut).add();

class _FoodsInDoubt extends _WishFoods {
  _FoodsInDoubt(
    super._text,
    super._lexicon,
    this._doubts,
    this._keptOut,
    this._leftOut,
  );

  final List<AllergyDoubt> _doubts;
  final Set<String> _keptOut;
  final Set<String> _leftOut;

  void add() {
    _addDetached();
    _addJoinedNo();
    final bare = _doubts.where((d) => _namesNoFood(d)).toList();
    final beside = [for (final doubt in bare) ..._besideBare(doubt.phrase)];
    _askAsOne(bare, beside);
    final asked = {
      ...beside,
      ..._listedWithRefused(),
      ..._joinedToRefused(),
      ..._listedBefore(),
      ..._listedAfter(),
      ..._refusedToo(),
      ..._listedAfterNo(),
      ..._afterEnglishNo(),
    };
    final words = {
      for (final i in asked.toList()..sort())
        if (!_isCovered(_word(i))) _word(i),
    };
    final firstBare = _doubts.indexWhere(_namesNoFood);
    // The foods come first: after "nötter" the word "allergi" is easy to
    // answer, and the other way round it is not.
    _doubts.insertAll(firstBare < 0 ? _doubts.length : firstBare, [
      for (final word in words)
        AllergyDoubt(phrase: word, suggestedAllergen: _allergenOf(word)),
    ]);
  }

  /// "Nötter allergi" and "ägg tål hon inte" are one question about one food,
  /// so a yes takes the whole of it.
  void _askAsOne(List<AllergyDoubt> bare, List<int> beside) {
    if (bare.length != 1 || beside.length != 1) return;
    final food = beside.single;
    final allergen = _allergenOf(_word(food));
    if (allergen == null || _isCovered(_word(food))) return;
    final said = bare.single.phrase.split(' ');
    final places = _placesOf(said);
    if (places.length != 1) return;
    final from = places.single;
    final to = from + said.length - 1;
    var (first, last) = food < from ? (food, to) : (from, food);
    if (last - first > 6) return;
    for (var i = first; i <= last; i++) {
      final isPlain =
          i == food ||
          i >= from && i <= to ||
          !_isAnyFood(i) && !_isCalendar(i) && _word(i) != ',';
      if (!isPlain) return;
    }
    if (last + 1 < _parts.length && _word(last + 1) == ')') last++;
    _doubts[_doubts.indexOf(bare.single)] = AllergyDoubt(
      phrase: _text.substring(_parts[first].start, _parts[last].end),
      suggestedAllergen: allergen,
    );
  }

  /// "Allergi", "allergisk mot" or "inte" with no food in it.
  bool _namesNoFood(AllergyDoubt doubt) {
    if (doubt.suggestedAllergen != null || doubt.suggestedDiet != null) {
      return false;
    }
    final negations = {
      for (final no in _lexicon.of(LexiconCategory.negationWords).keys)
        ...no.split(' '),
    };
    return doubt.phrase
        .split(' ')
        .every(
          (word) =>
              negations.contains(word) ||
              word == 'ok' ||
              _WishFoods._bareAllergy.hasMatch(word),
        );
  }

  /// The foods in the part of the wish that [phrase] stands in, and in the
  /// parts next to it that hold nothing but foods: "ägg, fisk, vi är
  /// allergiska", but not "fisk på fredag, sonen är allergisk".
  Iterable<int> _besideBare(String phrase) sync* {
    for (final place in _placesOf(phrase.split(' '))) {
      final (start, end) = _segment(place);
      yield* _foodsIn(start, end);
      var from = start;
      while (from > 0) {
        final (s, e) = _segment(from - 2);
        if (!_isOnlyFoods(s, e)) break;
        yield* _foodsIn(s, e);
        from = s;
      }
      var to = end;
      while (to + 1 < _parts.length) {
        final (s, e) = _segment(to + 1);
        if (!_isOnlyFoods(s, e)) break;
        yield* _foodsIn(s, e);
        to = e;
      }
    }
  }

  /// The foods in one list with a food that is refused or asked about.
  Iterable<int> _listedWithRefused() sync* {
    var list = <int>[];
    for (var i = 0; i <= _parts.length; i++) {
      final goesOn =
          i < _parts.length &&
          (_isRisk(i) ||
              list.isNotEmpty &&
                  (_isAnd(i) || _isHyphen(i) || _word(i) == ','));
      if (goesOn) {
        if (_isRisk(i)) list.add(i);
        continue;
      }
      if (list.any((at) => _isRefused(_word(at)))) yield* list;
      list = [];
    }
  }

  /// Foods of any kind that an "och" joins to one a no stands beside: "kiwi
  /// och äpple är förbjudet". Without the no it is a wish: "fisk och potatis".
  Iterable<int> _joinedToRefused() sync* {
    final said = {
      for (final doubt in _doubts)
        if (WishText.tokens(doubt.phrase) case final words
            when words.any(_isNo))
          ...words,
    };
    for (var i = 0; i < _parts.length; i++) {
      if (!said.contains(_word(i)) || !_isPlainFood(i)) continue;
      for (final step in const [-2, 2]) {
        var at = i + step;
        while (at >= 0 &&
            at < _parts.length &&
            _isAnd(at - step ~/ 2) &&
            _isPlainFood(at)) {
          yield at;
          at += step;
        }
      }
    }
  }

  bool _isRefused(String word) =>
      _leftOut.contains(word) ||
      _isAsked(word) ||
      _keptOut.contains(_allergenOf(word)) && !_isFreeWordFor(word);

  /// Whether a "-fri" word alone keeps the food out: "nötfria kakor och
  /// nötter" is no list of refusals.
  bool _isFreeWordFor(String word) => _parts.any(
    (p) => allergenFreeKey(p.word, _lexicon) == _allergenOf(word),
  );

  /// The foods of a list that an "-allergi" or "-fri" word ends: "ägg och
  /// nötfritt", "räkor och glutenfritt".
  Iterable<int> _listedBefore() sync* {
    for (var i = 1; i < _parts.length; i++) {
      final isAllergy = _isAllergyCompound(_word(i));
      // "Ägg och nöt fritt" ends in two words.
      final isParted = _isPartedFree(i);
      if (!isAllergy && !isParted && !_isFreeCompound(_word(i))) continue;
      final isEnglish = _word(i).endsWith('free');
      // "Pasta med ägg och nötfria kakor" may still be without both.
      final isOfNext = _word(i).endsWith('fri') || _word(i).endsWith('fria');
      var isJoined = false;
      var isNearest = true;
      for (var at = isParted ? i - 2 : i - 1; at >= 0; at--) {
        final word = _word(at);
        if (_isAnd(at) || _isHyphen(at)) isJoined = true;
        if (_isAnd(at) ||
            _isHyphen(at) ||
            word == ',' ||
            _alsoFree.contains(word) ||
            // The parser moves "5 middagar" to the front of its part.
            _isCount(at)) {
          continue;
        }
        final isCut = _isCutShort(at);
        // "Xylitol and gluten-free": the free is for both in English.
        final isEnglishPair =
            isEnglish && isJoined && isNearest && _mayBeFood(at);
        if (!isCut && !_isRisk(at) && !isEnglishPair) break;
        final before = at > 0 ? _word(at - 1) : '';
        if (!isCut &&
            (before == 'med' && (isAllergy || !isOfNext) ||
                !isJoined && const {'gärna', 'hellre'}.contains(before))) {
          break;
        }
        isNearest = false;
        yield at;
      }
    }
  }

  /// What may stand before the "-fri" word that ends a list.
  static const _alsoFree = {'helt', 'även', 'också', 'dessutom', 'plus'};

  /// The foods said to be refused as an earlier one is: "fisk är förbjudet,
  /// ägg också", "samma med ägg", "räkor är bannlysta, ägg med".
  Iterable<int> _refusedToo() sync* {
    final first = [for (var i = 0; i < _parts.length; i++) i].indexWhere(
      (i) =>
          isAllergyWord(_word(i), _lexicon) ||
          _isAnyFood(i) && _isRefused(_word(i)),
    );
    if (first < 0) return;
    for (var from = first + 1; from < _parts.length;) {
      final (_, end) = _segment(from);
      final said = [for (var i = from; i < end; i++) i];
      from = end + 1;
      final words = said.map(_word);
      if (words.any(_wishes.contains) && !words.any(_isNo)) continue;
      bool isWithIt(int i) =>
          _word(i) == 'med' &&
          i > said.first &&
          _isPlainFood(i - 1) &&
          !said.any((at) => at > i && _isAnyFood(at));
      if (!words.any(_too.contains) && !said.any(isWithIt)) continue;
      // "Kiwi också" can only be about the kiwi, "pasta på fredag också" may
      // be a wish.
      final isShort = said.every(
        (i) =>
            _isPlainFood(i) ||
            _too.contains(_word(i)) ||
            _isAnd(i) ||
            const {'med', 'tack'}.contains(_word(i)),
      );
      yield* said.where(isShort ? _isPlainFood : _isRisk);
    }
  }

  static const _too = {
    'precis',
    'lika',
    'tillika',
    'tillsammans',
    'också',
    'oxå',
    'okså',
    'ocksa',
    'även',
    'likaså',
    'likadant',
    'samma', //
    'detsamma', 'dito', 'heller', 'gäller', 'liksom', 'plus',
    'dessutom', 'inklusive',
  };
  static const _wishes = {
    'gärna', 'hellre', 'helst', 'vill', 'gillar', 'älskar', 'önskar', //
  };

  /// The foods a no goes on to after it: "fisk är förbjudet och ägg", but not
  /// "fisk är förbjudet, räkor på fredag".
  Iterable<int> _listedAfterNo() sync* {
    for (final doubt in _doubts) {
      final said = doubt.phrase.split(' ');
      if (!said.any(_isNo)) continue;
      for (final place in _placesOf(said)) {
        var from = place + said.length;
        while (from < _parts.length) {
          final (_, end) = _segment(from);
          if (end > from && !_isOnlyFoods(from, end)) break;
          yield* _foodsIn(from, end);
          from = end + 1;
        }
      }
    }
  }

  /// "Nötallergi och räkor", "nötfritt, räkor" and "gluten-free and egg" may
  /// go on with what to be without. "Nötfritt, räkor på fredag" does not.
  Iterable<int> _listedAfter() sync* {
    for (var i = 0; i + 2 < _parts.length; i++) {
      final isFree = _isPartedFree(i) || _isFreeCompound(_word(i));
      if (!isFree && !_isAllergyCompound(_word(i))) continue;
      final isEnglish = isFree && _word(i).endsWith('free');
      var at = i + 1;
      // "Nötfria middagar och räkor".
      while (isFree && at < _parts.length && _isCount(at)) {
        at++;
      }
      final foods = <int>[];
      var isRefusal = false;
      while (at < _parts.length) {
        final from = at;
        var isJoined = false;
        for (; at < _parts.length; at++) {
          if (_isAnd(at) || _isHyphen(at)) {
            isJoined = true;
          } else if (_word(at) != ',') {
            break;
          }
        }
        if (at == _parts.length || at == from) break;
        if (!_isRisk(at) && !(isEnglish && isJoined && _mayBeFood(at))) break;
        isRefusal |= isJoined && (!isFree || isEnglish);
        foods.add(at++);
      }
      if (isRefusal || !_isPlaced(at)) yield* foods;
    }
  }

  /// Whether the food before [at] is given a day or a side: "räkor på
  /// fredag", "räkor med ris".
  bool _isPlaced(int at) =>
      at < _parts.length &&
      (_word(at) == 'med' ||
          _isDay(at) ||
          _word(at) == 'på' && at + 1 < _parts.length && _isDay(at + 1));

  /// "No almonds and celery", "free from egg": the menu reads no English no.
  Iterable<int> _afterEnglishNo() sync* {
    for (var i = 0; i < _parts.length; i++) {
      final isNo =
          const {'no', 'without', 'avoid'}.contains(_word(i)) ||
          _word(i) == 'from' && i > 0 && _word(i - 1) == 'free';
      if (!isNo) continue;
      for (var at = i + 1; at < _parts.length; at++) {
        if (_isRisk(at)) {
          yield at;
        } else if (!_isAnd(at) && !_isHyphen(at) && _word(at) != ',') {
          break;
        }
      }
    }
  }

  /// The "fritt" of "nöt fritt" and "nut free".
  bool _isPartedFree(int at) =>
      at > 0 && _detached.contains(_word(at)) && _isRisk(at - 1);

  /// "Socker fritt", "nut free": the ending stands alone, so nothing else
  /// sees that the word before it is refused.
  void _addDetached() {
    for (var i = 1; i < _parts.length; i++) {
      final ending = _word(i);
      if (!_detached.contains(ending)) continue;
      final word = _word(i - 1);
      final next = i + 1 < _parts.length ? _word(i + 1) : '';
      if (word.length < 3 || next.startsWith('fr')) continue;
      final folded = WishText.fold(word);
      if (_beforeFree.contains(folded) || _isCalendar(i - 1)) continue;
      final isNamed = RefusalWords.isNamed(folded) || _isAnyFood(i - 1);
      final isUnknown =
          !const {'fri', 'fria'}.contains(ending) &&
          RegExp('^[a-zåäö]+\$').hasMatch(word) &&
          !SearchTerms.isFiller(folded) &&
          !PlainWords.other.contains(folded);
      if (!isNamed && !isUnknown || _isCovered(word)) continue;
      _doubts.add(
        AllergyDoubt(
          phrase: '$word $ending',
          suggestedAllergen: _allergenOf(word),
        ),
      );
    }
  }

  static const _detached = {'fritt', 'frit', 'free', 'fri', 'fria'};

  /// Folded words before a "fritt" that says how something is done.
  static const _beforeFree = {
    'pommes', 'valj', 'valja', 'valjer', 'valt', 'laga', 'lagar', 'lagat', //
    'kor', 'kora', 'kort', 'helt', 'ganska', 'alldeles', 'vara', 'blir', 'bli',
    'leva', 'lever', 'tanka', 'tank', 'tolka', 'fantisera', 'lite', 'mer',
    'och', 'eller', 'samt', 'med', 'kanna', 'mixa', 'blanda', 'planera',
  };

  /// "Laxförbud", "tomatkänslig": a food and a no in one word.
  void _addJoinedNo() {
    for (final (:word, start: _, end: _) in _parts) {
      final folded = WishText.fold(word);
      if (_isAsked(word) || _leftOut.contains(word)) continue;
      // "Glutenfree" is read.
      if (allergenFreeKey(word, _lexicon) != null) continue;
      final isRefused =
          [
            for (var cut = 3; cut <= folded.length - 4; cut++) cut,
          ].any((cut) {
            final no = folded.substring(cut);
            final food = folded.substring(0, cut);
            return (no.startsWith('kanslig') ||
                    no.startsWith('overkanslig') ||
                    RefusalWords.endsInNo(no, _lexicon)) &&
                PlainWish.isFood(food, _nouns);
          });
      if (isRefused) _doubts.add(AllergyDoubt(phrase: word));
    }
  }

  bool _isAsked(String word) =>
      _doubts.any((d) => WishText.tokens(d.phrase).contains(word));

  bool _isCovered(String word) {
    // A question about another food of the same allergen does not cover this
    // one: a no to it says nothing of this food.
    return _leftOut.contains(word) ||
        _isAsked(word) ||
        _keptOut.contains(_allergenOf(word)) ||
        // "Ingen fisk, fiskrätt på fredag": what is made of it is out too.
        _keptOut.contains(DeniedFood.allergenOf(WishText.fold(word), _nouns));
  }
}
