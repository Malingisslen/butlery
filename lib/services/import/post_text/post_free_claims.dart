import 'package:butlery/services/import/post_text/post_food_tokens.dart';
import 'package:butlery/services/import/post_text/post_free_words.dart';

/// Reads which claims such as "nötfri" and "free from nuts" a sentence takes
/// back: "Nötfri? Tyvärr inte", "kan inte garanteras nötfri".
///
/// A negation counts only when the sentence's structure ties it to the claim,
/// since "glutenfria bullar som inte blir torra" are free from gluten. Which
/// words stand between the two is never judged. A negation left unread claims
/// nothing: the ingredient rows are still what is checked.
class PostFreeClaims {
  /// [free] holds the tokens of "nut free", and [foodEnd] gives the token
  /// after a food. [isSpent] tells that the negation is about something else,
  /// as in "contains no butter so it is dairy free", and [namesMore] that the
  /// next clause names a food as well. [listedClaim] gives the
  /// claim that ends the list after a "not": "not dairy, nut or gluten free".
  PostFreeClaims(
    this._words, {
    required List<PostFoodToken> tokens,
    required Set<int> free,
    required this.foodEnd,
    required this.isSpent,
    required this.namesMore,
    required this.listedClaim,
  }) {
    _find(tokens, free);
    for (final claim in _claims) {
      if (_nonFree.hasMatch(_at(claim.start)) ||
          _isCrossed(claim.start) ||
          _isAnsweredNo(claim) ||
          _isNotBefore(claim) ||
          _isFronted(claim)) {
        takenBack.addAll(claim.tokens);
      }
    }
  }

  final List<String> _words;
  final int? Function(int) foodEnd;
  final bool Function(int) isSpent;
  final bool Function(int) namesMore;
  final int? Function(int) listedClaim;

  final _claims = <({int start, int end, Set<int> tokens})>[];

  static final _nonFree = RegExp('^(?:icke|inte|ej|non|not)-');

  /// The tokens of the claims that are taken back. For "free from nuts" they
  /// include the nuts.
  final takenBack = <int>{};

  String _at(int i) => i >= 0 && i < _words.length ? _words[i] : '';

  static const _joins = {'och', 'eller', 'and', 'or', ',', '&', '/', '+'};

  void _find(List<PostFoodToken> tokens, Set<int> free) {
    for (var i = 0; i < _words.length; i++) {
      final start = i;
      final claimed = <int>{};
      if (const {'fri', 'fria', 'fritt', 'free'}.contains(_at(i)) &&
          !free.contains(i) &&
          PostFoodTokens.isNo(tokens, i)) {
        i += 2;
        for (var j = i; ; j++) {
          final end = foodEnd(j);
          if (end != null) {
            claimed.add(j);
            i = end;
            j = end - 1;
          } else if (!_joins.contains(_at(j))) {
            break;
          }
        }
      } else {
        // "Mjölkfri, nötfri och äggfri" is one claim.
        if (!free.contains(i)) continue;
        for (var j = i; free.contains(j) || _joins.contains(_at(j)); j++) {
          if (!free.contains(j)) continue;
          claimed.add(j);
          i = j + 1;
        }
      }
      _claims.add((start: start, end: i, tokens: claimed));
      i--;
    }
  }

  static const _phrases = {
    'långt': {'ifrån', 'från'},
    'far': {'from'},
    'glöm': {'det'},
    'forget': {'it'},
  };

  /// Whether [i] is a negation, and not of "no problem" or of a food.
  bool _isNo(int i) =>
      (PostFreeWords.isNegation(_at(i)) ||
          _phrases[_at(i)]?.contains(_at(i + 1)) == true) &&
      !isSpent(i) &&
      ![
        _at(i + 1),
        _at(i + 2),
      ].any((w) => RegExp('^(?:problem|worr|bekymmer)').hasMatch(w));

  static const _signs = {
    ',', '.', '!', '?', ':', ';', '(', ')', '-', '–', '—', '…', //
  };

  bool _isSign(int i) =>
      _at(i).isEmpty ||
      _signs.contains(_at(i)) &&
          // "100-procentigt".
          !(_at(i) == '-' && RegExp(r'^\d').hasMatch(_at(i - 1))) &&
          !(_at(i) == '.' && (_at(i - 1) == '.' || _at(i + 1) == '.'));

  static final _letterOrDigit = RegExp(r'^[\p{L}\p{N}]', unicode: true);

  /// Anything that is no word: a sign, an emoji or the end. A cross is an
  /// answer, and "&" joins.
  bool _isPause(int i) =>
      _at(i).isEmpty ||
      !_letterOrDigit.hasMatch(_at(i)) &&
          !PostFreeWords.crosses.contains(_at(i)) &&
          !_joins.difference(const {','}).contains(_at(i));

  int _pastPause(int from) {
    var i = from;
    while (i < _words.length && _isPause(i)) {
      i++;
    }
    return i;
  }

  // a) The answer to a question or a label.

  /// Where the answer to [claim] starts, or null when nothing is asked.
  int? _answerTo(({int start, int end, Set<int> tokens}) claim) {
    final label = _words.sublist(claim.end, _pastPause(claim.end)).indexOf(':');
    if (label >= 0) return claim.end + label + 1;
    final at = _words.indexOf('?', claim.end);
    return at < 0 ? null : at + 1;
  }

  /// The answer ends at the next claim, but "nötfri? Glutenfri? Nej" is one
  /// answer to both.
  int _answerEnd(int from) {
    for (final claim in _claims) {
      if (claim.start >= from && !_isAside(from, claim.start)) {
        return claim.start;
      }
    }
    return _words.length;
  }

  /// Whether what stands from [from] to [to] is at most "haha, good
  /// question": no answer, no food and three words outside the claims.
  bool _isAside(int from, int to) {
    var words = 0;
    for (var i = from; i < to; i++) {
      final claim = _claims.where((c) => c.start == i).firstOrNull;
      if (claim != null) {
        i = claim.end - 1;
      } else if (PostFreeWords.isNegation(_at(i)) ||
          PostFreeWords.isAssent(_at(i)) ||
          foodEnd(i) != null) {
        return false;
      } else if (!_isPause(i) && ++words > 3) {
        return false;
      }
    }
    return true;
  }

  bool _isAnsweredNo(({int start, int end, Set<int> tokens}) claim) {
    if (_isNoAtOnce(claim.end)) return true;
    final from = _answerTo(claim);
    if (from == null) return _isIfOnly(_pastPause(claim.end));
    final answer = [for (var i = from; i < _answerEnd(from); i++) i];
    // "Yes, and they are not dry", but not "yes, but it can't be promised".
    // "Haha! Yes" is one as well, and "it is, yes, not that" is none.
    final said = answer
        .where(
          (i) =>
              PostFreeWords.isYes(_at(i)) ||
              PostFreeWords.isNegation(_at(i)) ||
              _isNegating(i),
        )
        .firstOrNull;
    final saysYes =
        said != null &&
        PostFreeWords.isYes(_at(said)) &&
        (_pastPause(from) == said ||
            _isPause(said - 1) && _at(said - 1) != ',' && _isAside(from, said));
    if (saysYes && _isIfOnly(said)) return true;
    final isYes =
        saysYes &&
        !answer.any((i) => const {'men', 'but', 'dock'}.contains(_at(i)));
    // "Mjölkfri version?" and "Is it nut free?" ask about the claim itself.
    // "Are you looking for gluten free bread?" may go on to "don't miss
    // this", so there the "no" has to be the answer.
    final isAskedItself = _isPause(claim.end) || _isPause(claim.start - 1);
    return answer.any(
      (i) =>
          _isNo(i) &&
          (!isYes || PostFreeWords.isAnswer(_at(i))) &&
          (isAskedItself || _isWholeAnswer(i)),
    );
  }

  /// "Ja, om du byter smöret": a yes at [yes] with a condition.
  bool _isIfOnly(int yes) =>
      PostFreeWords.isYes(_at(yes)) &&
      PostFreeWords.isConditional(
        _words.skip(yes + 1).takeWhile((w) => !'.!?'.contains(w)).toList(),
      );

  /// "Nötfri - nej", "nut free (sadly not)" and "nötfri ❌". With no question
  /// the answer has to follow at once and be nothing else, since "glutenfri -
  /// inte alls torr" is prose. "Nötfri - tyvärr mandel i" is an answer too.
  bool _isNoAtOnce(int end) {
    final from = _pastPause(end);
    if (PostFreeWords.crosses.contains(_at(from)) && from == end ||
        PostFreeWords.plainNo.hasMatch(_at(from))) {
      return true;
    }
    var i = from;
    while (PostFreeWords.isNegation(_at(i))) {
      i++;
    }
    return i > from &&
        (_isPause(i) ||
            foodEnd(i) != null && PostFreeWords.isAnswer(_at(i - 1)));
  }

  bool _isWholeAnswer(int i) {
    if (PostFreeWords.isAnswer(_at(i))) return _isPause(i - 1);
    if (!_isPause(i + 1)) return false;
    return _isPause(i - 1) ||
        [for (var j = i; !_isPause(j); j--) _at(j)].any(
          (w) =>
              _links.contains(w) ||
              const {'finns', 'går', 'gör'}.contains(w) ||
              w != 'cannot' && w.endsWith("n't"),
        );
  }

  /// Whether a claim is asked about and has no answer yet.
  bool get isUnanswered => _claims.any((claim) {
    final from = _answerTo(claim);
    if (from == null) return false;
    final end = _answerEnd(from);
    return end == _words.length &&
        !_words
            .skip(from)
            .any(
              (w) => PostFreeWords.isNegation(w) || PostFreeWords.isAssent(w),
            );
  });

  /// Whether the answer may still come: nothing but an aside follows the
  /// question. After "glutenfri:" not even that, since a recipe may follow.
  bool get isWaiting => _claims.any((claim) {
    final from = _answerTo(claim);
    if (from == null) return false;
    return _words.indexOf('?', from - 1) >= 0
        ? _isAside(from, _words.length)
        : _pastPause(from) == _words.length &&
              !_words.skip(from).any(PostFreeWords.isAssent);
  });

  /// Whether words came after the question already: "Glutenfri? Bra fråga!".
  bool get hasAside {
    final asked = _words.lastIndexWhere((w) => w == '?' || w == ':');
    return isWaiting && _pastPause(asked + 1) < _words.length;
  }

  /// Whether the text is a reply and not a step, "vispa inte för länge": it
  /// starts or ends with the no.
  bool get isReply =>
      _words.any(PostFreeWords.isAnswer) ||
      PostFreeWords.isNegation(_at(_pastPause(0))) ||
      [for (var i = 0; i < _words.length; i++) i].any(
        (i) => PostFreeWords.isNegation(_at(i)) && _isPause(i + 1),
      );

  /// Whether the text is one claim and nothing more: "Glutenfri", where the
  /// next line may say "nej".
  bool get isBare =>
      _claims.length == 1 &&
      _pastPause(0) == _claims.single.start &&
      _pastPause(_claims.single.end) == _words.length &&
      !_words.any(PostFreeWords.isAssent);

  /// Whether an answer denies one food and goes on to another: "Nötfri? Inga
  /// mandlar men valnötter".
  bool get isAnsweredWithFood => _claims.any((claim) {
    final from = _answerTo(claim);
    return from != null &&
        [
          for (var i = from; i < _words.length; i++) i,
        ].any((i) => PostFreeWords.isNegation(_at(i)) && namesMore(i));
  });

  /// "❌ Glutenfri" and "❌ - glutenfri", but not where the cross is about
  /// what stands before it: "mjölkfri ❌ glutenfri", "nötter ❌, glutenfri".
  bool _isCrossed(int claim) {
    var i = claim - 1;
    while (i >= 0 && _isPause(i)) {
      i--;
    }
    if (!PostFreeWords.crosses.contains(_at(i))) return false;
    return i + 1 == claim ? !_claims.any((c) => c.end == i) : _isPause(i - 1);
  }

  // b) A "not" before the claim in its clause.

  static const _forms = {
    'är', 'blir', 'var', 'blev', 'is', 'are', 'was', 'were', //
  };

  /// Words that tie what stands before them to the claim: it is, it is
  /// promised to be.
  static const _links = {
    ..._forms, 'vara', 'bli', 'be', 'been', "it's", "that's", "isn't", //
    "aren't", "wasn't", 'isnt', 'arent', 'göras', 'kallas', 'sägas', 'räknas',
    'anses', 'made', 'called', 'considered',
  };
  static final _promise = RegExp('^(?:garant|guarant|lova|promis)');

  /// A "not", where "sadly" and "maybe" are none: "tyvärr blev ljudet dåligt
  /// i videon om glutenfritt bröd".
  bool _isNegating(int i) =>
      PostFoodTokens.isNot(_at(i)) ||
      PostFreeWords.determiners.contains(_at(i)) ||
      const {
        'knappast', 'knappt', 'hardly', 'långt', 'far', 'nästan', 'almost', //
        'nearly', 'barely',
      }.contains(_at(i));

  /// "Inte bara nötfri", "not your average gluten free bread".
  static const _notReally = {
    'bara', 'endast', 'enbart', 'only', 'just', 'your', 'vilken', 'vilket', //
    'vilka',
  };

  bool _isNotBefore(({int start, int end, Set<int> tokens}) claim) {
    for (var i = 0; i < claim.start; i++) {
      if (_isNo(i) && listedClaim(i) == claim.start) return true;
    }
    for (var i = claim.start - 1; i >= 0; i--) {
      if (_endsClause(i, claim.start)) {
        final before = _beforeInserted(i);
        if (before == i) return false;
        i = before;
        continue;
      }
      final isNextTo = i + 1 == claim.start;
      if (!_isNo(i) ||
          !isNextTo && !_isNegating(i) ||
          _notReally.contains(_at(i + 1))) {
        continue;
      }
      if (_isTakenForGranted(i, claim.start)) continue;
      if (_isOnlyNegated(i, claim)) return true;
      // "It's not hard to bake gluten free" is about the baking.
      final infinitive = _words
          .sublist(i, claim.start)
          .lastIndexWhere((w) => w == 'att' || w == 'to');
      final from = infinitive >= 0
          ? i + infinitive
          : PostFreeWords.determiners.contains(_at(i)) && !isNextTo
          ? i
          : _clauseStart(i, claim.start);
      for (var j = _clauseStart(i, claim.start); j < claim.start; j++) {
        if (_promise.hasMatch(_at(j)) || j >= from && _links.contains(_at(j))) {
          return true;
        }
      }
    }
    return false;
  }

  /// "Inte nötfri" and "inte helt nötfri", with no verb. "Missa inte
  /// glutenfria bullar" is about the buns, and "jag äter aldrig glutenfritt"
  /// about the eater.
  bool _isOnlyNegated(int no, ({int start, int end, Set<int> tokens}) claim) {
    if (no + 1 < claim.start) {
      return PostFreeWords.onlyDegree.hasMatch(
        _words.sublist(no + 1, claim.start).join(' '),
      );
    }
    final before = _at(no - 1);
    return _isPause(no - 1) ||
        PostFreeWords.opens.contains(before) ||
        PostFreeWords.isNegation(before) ||
        const {'nor', 'non'}.contains(_at(no)) ||
        const {'inte', 'ej', 'not'}.contains(_at(no)) && _isPause(claim.end);
  }

  int _clauseStart(int from, int claim) {
    var i = from;
    while (i > 0 && !_endsClause(i - 1, claim)) {
      i--;
    }
    return i;
  }

  bool _endsClause(int i, int claim) =>
      _isSign(i) ||
      const {
        'men', 'but', 'utan', 'eftersom', 'because', 'since', //
      }.contains(_at(i)) ||
      // "Inte svårt och är glutenfritt", "so it is gluten free".
      const {'och', 'and', 'samt', 'så', 'so'}.contains(_at(i)) &&
          [i + 1, i + 2].any((j) => j < claim && _links.contains(_at(j)));

  /// The first comma of "can't, sadly, be guaranteed" when [i] is the second,
  /// or [i].
  int _beforeInserted(int i) {
    if (_at(i) != ',') return i;
    var j = i - 1;
    while (j >= 0 && !_isSign(j)) {
      j--;
    }
    return _at(j) == ',' && i - j <= 5 ? j : i;
  }

  /// "You won't believe these are gluten free", "man märker inte att de är
  /// glutenfria". "I don't believe it is" and "can't tell if it is" are
  /// doubts.
  bool _isTakenForGranted(int no, int claim) {
    final near = [_at(no - 1), _at(no + 1), _at(no + 2)];
    final isSurprise =
        near.skip(1).any(const {'tro', 'believe'}.contains) &&
        !const {"don't", 'dont', "doesn't", 'doesnt'}.contains(_at(no));
    return (isSurprise || near.any(_noticing.contains)) &&
        !_words.sublist(no, claim).any(const {'om', 'if', 'whether'}.contains);
  }

  static const _noticing = {
    'märka', 'märker', 'märks', 'märkte', 'ana', 'anar', 'gissa', 'känna', //
    'känner', 'känns', 'tell', 'notice', 'noticed', 'guess', 'taste',
    'realise', 'realize',
  };

  // c) "Nötfri är kakan inte".

  bool _isFronted(({int start, int end, Set<int> tokens}) claim) {
    if (!_forms.contains(_at(claim.end))) return _isInverted(claim.end);
    for (var i = claim.end + 1; i < _words.length; i++) {
      if (_isSign(i) && !_isInsertedAt(i) ||
          const {'men', 'but', 'som', 'that'}.contains(_at(i))) {
        return false;
      }
      final isNo =
          _isNegating(i) && !PostFreeWords.determiners.contains(_at(i));
      // "Glutenfritt är inte svårt" is about gluten free food as such.
      if (isNo && _isNo(i) && (i > claim.end + 1 || _isSign(i + 1))) {
        return true;
      }
    }
    return false;
  }

  /// "Gluten free it is not", "nut free this cake isn't". The no has to end
  /// it, since "gluten free bread is not hard" is prose.
  bool _isInverted(int end) {
    if (!const {
      'it', "it's", 'this', 'that', "that's", 'these', 'they', 'den', 'det', //
      'de', 'detta', 'denna', 'dessa',
    }.contains(_at(end))) {
      return false;
    }
    for (var i = end; i <= end + 5 && !_isPause(i); i++) {
      if (_isNo(i) && _isNegating(i) && _isPause(i + 1)) {
        return [for (var j = end; j <= i; j++) _at(j)].any(_links.contains);
      }
    }
    return false;
  }

  /// Either comma of a few inserted words.
  bool _isInsertedAt(int i) =>
      _beforeInserted(i) != i ||
      _at(i) == ',' &&
          [
            for (var j = i + 2; j <= i + 5; j++) j,
          ].any((j) => _beforeInserted(j) == i);
}
