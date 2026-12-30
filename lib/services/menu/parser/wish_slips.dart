/// Reads the week's wish with its misspelled words put right (Malin
/// 2026-12-24): "snabt" is "snabbt", "fredga" is "fredag". What was read is
/// always told. A word that may be a diet or an allergy is asked about, never
/// put right. Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/menu/parser/words_near_wish.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/risk_slip.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/utils/text/likely_slip.dart';
import 'package:butlery/utils/text/one_slip.dart';

typedef WishReader = ParsedMenuRequest Function(String prompt, Lexicon lexicon);

class WishSlips {
  WishSlips(Lexicon lexicon, this._read)
    : _guessing = lexicon,
      _lexicon = lexicon.withoutDemandGuesses();

  /// The lexicon that reads a misspelled demand as the nearest one.
  final Lexicon _guessing;
  final Lexicon _lexicon;

  /// Reads a wish as it is spelled.
  final WishReader _read;

  late final RiskSlip _risk = RiskSlip(_lexicon);

  /// Each try reads the whole wish again.
  static const _mostTries = 8;

  ParsedMenuRequest read(String prompt) {
    var text = prompt;
    var wish = _read(prompt, _lexicon);
    final slips = <WishSlip>[];
    for (final typed in _suspects(prompt, wish).take(_mostTries)) {
      final meant = _meant(typed);
      if (meant == null) continue;
      final tried = _put(text, typed, meant.word);
      final reread = _read(tried, _lexicon);
      if (!_keepsEveryDemand(wish, reread, typed, meant)) continue;
      text = tried;
      wish = reread;
      slips.add(WishSlip(typed: typed, read: meant.word));
    }
    final doubts = _demandDoubts(prompt, wish);
    if (slips.isEmpty && doubts.isEmpty) return wish;
    final trace = wish.trace;
    return wish.copyWith(
      rawPrompt: prompt,
      trace: ExtractionTrace(
        understood: trace.understood,
        notUnderstood: trace.notUnderstood,
        warnings: trace.warnings,
        allergyDoubts: List.unmodifiable([...trace.allergyDoubts, ...doubts]),
        slips: List.unmodifiable(slips),
      ),
    );
  }

  /// The misspelled day names in [text], for a field that reads the day itself.
  List<WishSlip> daysIn(String text) {
    return [
      for (final typed in WishText.tokens(text.toLowerCase()).toSet())
        if (!_isInLexicon(typed))
          if (_meant(typed) case final meant? when _isDay(meant.word))
            WishSlip(typed: typed, read: meant.word),
    ];
  }

  /// [text] with each of [slips] put right.
  static String applyTo(String text, List<WishSlip> slips) =>
      slips.fold(text, (said, slip) => _put(said, slip.typed, slip.read));

  /// [text] asking for the diet of [slip], which the person has said yes to.
  /// A "utan" or "inte" before the word would take the diet back, and what it
  /// refuses besides must stay refused, so "utan vegna, nötter" becomes
  /// "veganskt, utan nötter".
  static String asDemand(String text, WishSlip slip) {
    final place = placeOf(slip.typed, text);
    if (place == null) return '$text, ${slip.read}';
    final before = text.substring(0, place.start);
    final after = text.substring(place.end);
    if (!_openNo.hasMatch(before)) return applyTo(text, [slip]);
    final rest = after.replaceFirst(_listMark, '');
    if (!_endsHere.hasMatch(after)) return '${slip.read}, $before$rest';
    final kept = before.replaceFirst(_lastNo, '');
    if (kept.length == before.length) return applyTo(text, [slip]);
    final gap = kept.isEmpty || kept.endsWith(',') ? '' : ',';
    return '$kept$gap${kept.isEmpty ? '' : ' '}${slip.read}$after';
  }

  /// Whether a "utan" or "inte" stands before [word] in its sentence, or
  /// [word] does not stand in [text] as written.
  static bool isRefused(String word, String text) {
    final place = placeOf(word, text);
    return place == null || _openNo.hasMatch(text.substring(0, place.start));
  }

  static const _no =
      '(?<![a-zåäö])(?:utan|inte|ej|inga|inget|ingen|slipp|slippa|aldrig|varken)';
  static final _openNo = RegExp(
    '$_no(?![a-zåäö])[^.!?\\n]*\$',
    caseSensitive: false,
  );
  static final _lastNo = RegExp(
    '[\\s]*$_no\\s+(?:ha\\s+)?\$',
    caseSensitive: false,
  );
  static final _endsHere = RegExp(r'^\s*(?:[.!?\n]|$)');
  static final _listMark = RegExp(
    r'^[\s,;]*(?:(?:och|eller|samt)(?![a-zåäö]))?\s*',
    caseSensitive: false,
  );

  /// Where [word] stands in [text] as a word of its own, or null.
  static ({int start, int end})? placeOf(String word, String text) {
    final match = _asWord(word).firstMatch(text);
    return match == null ? null : (start: match.start, end: match.end);
  }

  static String _put(String text, String typed, String read) =>
      text.replaceAllMapped(
        _asWord(typed),
        (m) => m[0]![0] == typed[0]
            ? read
            : read[0].toUpperCase() + read.substring(1),
      );

  static RegExp _asWord(String word) => RegExp(
    '(?<![a-zåäö])${RegExp.escape(word)}(?![a-zåäö])',
    caseSensitive: false,
  );

  /// The words of [prompt] the wish left unread, left out of the dishes or
  /// only guessed at, in the order they stand.
  Set<String> _suspects(String prompt, ParsedMenuRequest wish) {
    final unread = _openWords(wish);
    return {
      for (final word in WishText.tokens(prompt.toLowerCase()))
        if (unread.contains(word) ||
            _isGuessed(word) ||
            (!_isInLexicon(word) && isRefused(word, prompt)))
          word,
    };
  }

  /// What the wish left unread, and what it took for a dish to leave out: in
  /// "utan nötter, vegna" that is the diet too.
  static Set<String> _openWords(ParsedMenuRequest wish) => {
    ..._unreadWords(wish),
    for (final tag in _excludedIn(wish)) ...WishText.tokens(tag),
  };

  static Set<String> _unreadWords(ParsedMenuRequest wish) =>
      wish.trace.notUnderstood.expand(WishText.tokens).toSet();

  static Set<String> _excludedIn(ParsedMenuRequest wish) => {
    ...wish.globalExcludedTags,
    for (final part in _partsOf(wish)) ...part.excludedTags,
  };

  static Iterable<RecipeConstraint> _partsOf(ParsedMenuRequest wish) => [
    for (final slot in wish.slotRequests) ...slot.subRequests,
    for (final pin in wish.dayPins) pin.constraint,
  ];

  static const _guessedAt = [
    LexiconCategory.mealStems,
    LexiconCategory.cuisineStems,
    LexiconCategory.formatStems,
    LexiconCategory.themeStems,
    LexiconCategory.dietaryStems,
  ];

  bool _isGuessed(String word) =>
      word.length >= _shortest &&
      !_isInLexicon(word) &&
      _guessedAt.any((c) => lexiconLookup(word, _lexicon.of(c)) != null);

  bool _isInLexicon(String word) => LexiconCategory.values.any(
    (c) =>
        _lexicon.of(c).containsKey(word) ||
        _lexicon.of(c).containsKey(stripDiacritics(word)),
  );

  static const _shortest = 5;

  /// Words the parser reads by a rule of its own.
  static const _alsoRead = [
    'snabbt', 'snabb', 'snabba', 'halvtimme', 'storsparvecka', 'snålt', //
    'sparsamt', 'budgetvecka', 'sparvecka',
  ];

  /// Every word a slip may be put right to, and whether it only says when.
  late final Map<String, ({String value, bool isWhen})> _targets = {
    for (final word in _alsoRead) word: (value: word, isWhen: false),
    for (final (category, isWhen) in const [
      (LexiconCategory.formatStems, false),
      (LexiconCategory.themeStems, false),
      (LexiconCategory.cuisineStems, false),
      (LexiconCategory.timeKeywords, false),
      (LexiconCategory.numbers, true),
      (LexiconCategory.mealStems, true),
      (LexiconCategory.dayNames, true),
    ])
      for (final MapEntry(:key, :value) in _spelled(_lexicon.of(category)))
        key: (value: '${category.name} $value', isWhen: isWhen),
  };

  /// The entries of [words] without those that only lack the dots of another.
  static Iterable<MapEntry<String, String>> _spelled(
    Map<String, String> words,
  ) {
    final undotted = {
      for (final word in words.keys)
        if (stripDiacritics(word) != word) stripDiacritics(word),
    };
    return words.entries.where(
      (e) => !e.key.contains(RegExp('[ -]')) && !undotted.contains(e.key),
    );
  }

  /// The one word [typed] is a clear slip of, or null.
  ({String word, bool isWhen})? _meant(String typed) {
    if (!_mayBeWrong(typed)) return null;
    final near = [
      for (final word in _targets.keys)
        if (_isSlipOf(typed, word)) word,
    ];
    final swapped = near.where((word) => isSwappedSlip(typed, word)).toList();
    final fits = swapped.isEmpty ? near : swapped;
    if (fits.isEmpty) return null;
    if ({for (final word in fits) _targets[word]!.value}.length > 1) {
      return null;
    }
    // "billitg" is as near two forms of one word.
    final word = fits.firstWhere(
      (word) => word.length == typed.length,
      orElse: () => fits.first,
    );
    return (word: word, isWhen: _targets[word]!.isWhen);
  }

  /// A name of four letters lies near half the language, so of those only
  /// the same letters in the wrong order ("fyar") or a letter too many or too
  /// few of two alike ("femm", "piza") count.
  bool _isSlipOf(String typed, String word) {
    if (word.length < 3) return false;
    if (_undoubled(typed) == _undoubled(word)) return true;
    if (word.length < _shortest || typed.length < _shortest) {
      return isSwappedSlip(typed, word) && isOneSlip(typed, word);
    }
    // "onsda" is "onsdag".
    if (_isDay(word) &&
        word.length == typed.length + 1 &&
        word.startsWith(typed)) {
      return true;
    }
    return isLikelySlip(typed, word) ||
        isLikelySlip(stripDiacritics(typed), stripDiacritics(word));
  }

  bool _isDay(String word) =>
      _lexicon.of(LexiconCategory.dayNames).containsKey(word);

  static String _undoubled(String word) => stripDiacritics(
    word,
  ).replaceAll('ck', 'k').replaceAllMapped(_double, (m) => m[1]!);

  static final _double = RegExp(r'(.)\1+');

  bool _mayBeWrong(String typed) {
    final folded = WishText.fold(typed);
    return typed.length >= _shortest - 1 &&
        !_isInLexicon(typed) &&
        (!_isKnown(folded) || _isTargetByEar(typed)) &&
        !wordsNearWish.contains(typed) &&
        !_saysNo(typed, folded) &&
        _nearDiet(typed) == null &&
        _nearFree(typed) == null;
  }

  /// The word lists tell neither dots nor doubled letters apart, so "snåbbt"
  /// and "kykling" would be the words they are slips of.
  bool _isTargetByEar(String typed) => _targets.keys.any(
    (word) => word != typed && _undoubled(word) == _undoubled(typed),
  );

  static bool _isKnown(String folded) =>
      RiskSlip.isKnown(folded) || PlainWords.isInVocabulary(folded);

  /// Whether the word is, or is a slip away from, an allergy, a food people
  /// are allergic to, or a word that may refuse one.
  bool _saysNo(String typed, String folded) =>
      isAllergyWord(typed, _lexicon) ||
      // Not "fre", as in "fisk fre".
      typed == 'free' ||
      _risk.near(folded).isNotEmpty ||
      _risk.startOf(folded) != null ||
      _risk.nearAllergyWord(folded) != null ||
      _risk.gluedNo(folded) != null ||
      nearAllergenNoun(typed, _lexicon) != null ||
      PlainWords.isBite(folded) ||
      _refusals.any((no) => isOneSlip(folded, no));

  late final Set<String> _refusals = {
    for (final no in _lexicon.of(LexiconCategory.negationWords).keys)
      for (final word in WishText.tokens(no))
        if (word.length > 3) WishText.fold(word),
  };

  /// Whether [reread], the wish with [typed] put right, says all that [wish]
  /// did and what was put right too.
  bool _keepsEveryDemand(
    ParsedMenuRequest wish,
    ParsedMenuRequest reread,
    String typed,
    ({String word, bool isWhen}) meant,
  ) {
    if (_unreadWords(reread).contains(meant.word)) return false;
    final before = _demandsOf(wish)..remove('not $typed');
    // "utan mjölk, pasta på fredga" is read as a list of things to leave out
    // until the day ends it. No dish is an allergy.
    if (meant.isWhen) before.removeAll(_noDish);
    if (!_demandsOf(reread).containsAll(before)) return false;
    final asked = {for (final d in wish.trace.allergyDoubts) d.phrase};
    final asks = {for (final d in reread.trace.allergyDoubts) d.phrase};
    if (!asked.containsAll(asks)) return false;
    // "fredga vegetarisk pasta" may not become a pasta of any kind beside a
    // vegetarian Friday.
    final dishes = _partsOf(reread).toList();
    if (!_partsOf(
      wish,
    ).every((dish) => dishes.any((d) => _isAsStrict(d, dish)))) {
      return false;
    }
    // "fisk på fredga" is asked about only because of the day. Any other word
    // beside a food in doubt stays in doubt.
    return meant.isWhen || asks.containsAll(asked);
  }

  late final Set<String> _noDish = {
    for (final category in const [
      LexiconCategory.formatStems,
      LexiconCategory.themeStems,
    ])
      for (final tag in _lexicon.of(category).values) 'not $tag',
  };

  static bool _isAsStrict(RecipeConstraint after, RecipeConstraint before) =>
      after.dietaryFree.containsAll(before.dietaryFree) &&
      after.allergenFree.containsAll(before.allergenFree) &&
      after.requiredTags.containsAll(before.requiredTags) &&
      after.searchTerms.containsAll(before.searchTerms) &&
      (before.isSoft || !after.isSoft);

  static Set<String> _demandsOf(ParsedMenuRequest wish) => {
    ...wish.globalAllergenAvoid,
    ...wish.globalDietaryRequire,
    for (final tag in wish.globalExcludedTags) 'not $tag',
    for (final part in _partsOf(wish)) ...[
      ...part.allergenFree,
      ...part.dietaryFree,
      for (final tag in part.excludedTags) 'not $tag',
    ],
  };

  /// The misspelled demands of [prompt], allergies first. Every word the
  /// guessing lexicon would have read as a demand is here, so none is lost
  /// for being asked about.
  List<AllergyDoubt> _demandDoubts(String prompt, ParsedMenuRequest wish) {
    final open = {
      for (final word in WishText.tokens(prompt.toLowerCase()))
        if (!wish.trace.allergyDoubts.any((d) => d.phrase.contains(word))) word,
    };
    return [
      for (final word in open)
        if (_nearFree(word) case final food?)
          AllergyDoubt(phrase: word, suggestedAllergen: food),
      for (final word in open)
        if (_nearFree(word) == null)
          if (_nearDiet(word) case final diet?)
            AllergyDoubt(phrase: word, suggestedDiet: diet),
    ];
  }

  /// The food a misspelled "-fri" word names: "fläskri" is "fläskfri".
  String? _nearFree(String typed) =>
      _isInLexicon(typed) ||
          wordsNearWish.contains(typed) ||
          allergenFreeKey(typed, _lexicon) != null
      ? null
      : allergenFreeKey(typed, _guessing);

  /// The diet word [typed] is a slip or, in a long word, two away from.
  String? _nearDiet(String typed) {
    if (_isInLexicon(typed) ||
        wordsNearWish.contains(typed) ||
        dietLookup(typed, _lexicon) != null) {
      return null;
    }
    final guess = dietLookup(typed, _guessing);
    final guessed = guess == null ? null : _asDish(guess, guess);
    if (typed.length < _shortest || _isKnown(WishText.fold(typed))) {
      return guessed;
    }
    final diets = _lexicon.of(LexiconCategory.dietaryStems);
    String? nearest;
    var least = 3;
    for (final MapEntry(key: word, :value) in _spelled(diets)) {
      if (value == childFriendlyKey || word.length < _shortest) continue;
      if (isWordFormOf(typed, word)) continue;
      final away = DeniedFood.distance(typed, word);
      final isNear = typed.length < 7
          ? isLikelySlip(typed, word)
          : away <= (typed.length > 8 && word.length > 8 ? 2 : 1);
      if (!isNear || away >= least) continue;
      least = away;
      nearest = word;
    }
    return nearest == null ? guessed : _asDish(nearest, diets[nearest]!);
  }

  /// The word as it is asked about: "vegan" and "vegansk" as "veganskt".
  static String _asDish(String word, String diet) =>
      word.endsWith('ska') || word.endsWith('skt')
      ? word
      : switch (diet) {
          'pescetarian' => 'pescetariskt',
          _ when diet.endsWith('sk') => '${diet}t',
          _ => diet,
        };
}
