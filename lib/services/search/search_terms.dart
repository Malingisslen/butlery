import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/search_foods.dart';
import 'package:butlery/services/search/search_meaning.dart';
import 'package:butlery/services/search/search_qualities.dart';
import 'package:butlery/services/search/search_words.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/search/word_forms.dart';

/// One thing asked of a recipe. It is met when the recipe says one of
/// [words], or has what the word means.
class SearchTerm {
  const SearchTerm(
    this.said, {
    this.words = const [],
    this.meaning,
    this.freeFrom,
    this.either = const [],
    this.portions,
  });

  /// As it was typed, folded.
  final String said;

  /// What to look for in the recipe's text, folded.
  final List<String> words;
  final SearchMeaning? meaning;

  /// The allergen a "-fri" word keeps out.
  final String? freeFrom;

  /// Terms of which one is enough: "lax eller torsk", or the two halves of
  /// "laxpasta".
  final List<List<SearchTerm>> either;

  final int? portions;

  /// A diet or an allergen, which is never loosened, corrected or left out.
  bool get isDemand => meaning?.diet != null || freeFrom != null;

  /// How the dish is, rather than what it is or what is in it.
  bool get isDescriptive => !isDemand && (meaning?.descriptive ?? false);

  bool get isMeal => meaning?.meals.isNotEmpty ?? false;

  bool get isPlainWord => meaning == null && freeFrom == null;
}

/// Reads a typed search into [SearchTerm]s. Pure; no AI.
///
/// A no is not read here: `TypedWish` takes it out of the text first.
class SearchTerms {
  const SearchTerms._();

  static const _meanings = [...searchQualities, ...searchFoods];
  static final Map<String, SearchMeaning> _phrases = _index((w) => w);
  static final Map<String, SearchMeaning> _stems = {
    for (final MapEntry(:key, :value) in _phrases.entries)
      if (!key.contains(' ')) WordForms.stem(key): value,
  };
  static final int _longestPhrase = _phrases.keys
      .map((phrase) => phrase.split(' ').length)
      .reduce((a, b) => a > b ? a : b);
  static final Map<String, List<String>> _aliases = () {
    final aliases = <String, List<String>>{};
    searchAliases.forEach((word, other) {
      aliases
          .putIfAbsent(_fold(word), () => [])
          .addAll(other.split('|').map(_fold));
    });
    return aliases;
  }();
  static final Set<String> _fillers = {
    for (final word in searchFillers.split(' ')) _fold(word),
  };

  static Map<String, SearchMeaning> _index(String Function(String) key) {
    final index = <String, SearchMeaning>{};
    for (final meaning in _meanings) {
      for (final phrase in meaning.words.split('|')) {
        index.putIfAbsent(_words(phrase).join(' '), () => meaning);
      }
    }
    final lexicon = CodeLexiconProvider.lexicon;
    lexicon.of(LexiconCategory.dietaryStems).forEach((word, diet) {
      index.putIfAbsent(
        _words(word).join(' '),
        () => SearchMeaning(word, diet: diet),
      );
    });
    for (final (category, descriptive) in const [
      (LexiconCategory.cuisineStems, true),
      (LexiconCategory.formatStems, false),
      (LexiconCategory.themeStems, true),
    ]) {
      lexicon.of(category).forEach((word, tag) {
        index.putIfAbsent(
          _words(word).join(' '),
          () => SearchMeaning(word, tags: {tag}, descriptive: descriptive),
        );
      });
    }
    return index;
  }

  static String _fold(String word) => WishText.fold(WishText.plain(word));
  static List<String> _words(String text) =>
      WishText.tokens(text).map(WishText.fold).toList();

  /// The words a slip may be corrected to, beside those of the library.
  static Iterable<String> get knownWords => _phrases.keys
      .followedBy(_aliases.keys)
      .where((word) => !word.contains(' '));

  /// Whether the folded [word] or phrase means something here.
  static bool knows(String word) =>
      _phrases.containsKey(word) ||
      !word.contains(' ') &&
          (_meaningOf(word) != null || _aliases.containsKey(word));

  /// Whether the folded [word] is in the vocabulary as it is written. [knows]
  /// also takes a word with the same stem: "gasar" for "gäst".
  static bool isWritten(String word) =>
      _phrases.containsKey(word) ||
      _aliases.containsKey(word) ||
      isFiller(word);

  /// Whether the folded [word] says nothing about which recipe is meant.
  static bool isFiller(String word) => _fillers.contains(word);

  static int get longestPhrase => _longestPhrase;

  /// Every folded food and dish the vocabulary looks for.
  static Iterable<String> get foods => _meanings
      .expand((meaning) => meaning.foods.split(' '))
      .where((food) => food.isNotEmpty)
      .map(_fold);

  /// The folded word [folded] as it is spelled, when the vocabulary has it.
  static String? spelled(String folded) => _spelled[folded];
  static final Map<String, String> _spelled = {
    for (final meaning in _meanings)
      for (final word in meaning.words.split('|')) _fold(word): word,
    for (final word in searchAliases.keys) _fold(word): word,
  };

  /// The phrases of the vocabulary that hold a no but refuse no food
  /// ("aldrig lagat", "inte så svårt"), the longest first.
  static final List<(String, SearchMeaning)> saidWithNo = [
    for (final meaning in _meanings)
      for (final phrase in meaning.words.split('|'))
        if (phrase.contains(' ') && _no.hasMatch(phrase)) (phrase, meaning),
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  static final _no = RegExp(
    '(?:^| )(?:aldrig|inte|ej|utan|slippa|never|not|no|inget|noll) ',
  );

  /// The diets and the "-fri" words, which no slip may take away.
  static final Set<String> demandWords = {
    for (final MapEntry(:key, :value) in _phrases.entries)
      if (value.diet != null && !key.contains(' ')) key,
    for (final food in const ['gluten', 'laktos', 'mjolk', 'agg', 'not'])
      for (final end in const ['fri', 'fritt', 'fria']) '$food$end',
  };

  static List<SearchTerm> read(String text) {
    final tokens = _words(text.replaceAll('/', ' eller '));
    if (tokens.length == 1) return [_term(tokens.single)];
    final terms = <SearchTerm>[];
    var or = false;
    void add(SearchTerm term) {
      // A "-fri" word is never one of two ways out: "glutenfritt eller fisk"
      // must not show fish with gluten.
      if (or &&
          terms.isNotEmpty &&
          term.freeFrom == null &&
          terms.last.freeFrom == null) {
        final before = terms.removeLast();
        terms.add(
          SearchTerm(
            '${before.said} ${term.said}',
            either: [
              ...before.isEither
                  ? before.either
                  : [
                      [before],
                    ],
              [term],
            ],
          ),
        );
      } else {
        terms.add(term);
      }
      or = false;
    }

    var i = 0;
    while (i < tokens.length) {
      final taken = _minutes(tokens, i) ?? _amount(tokens, i);
      if (taken != null) {
        if (taken.$2 != null) add(taken.$2!);
        i += taken.$1;
        continue;
      }
      final phrase = _phrase(tokens, i);
      if (phrase != null) {
        add(phrase.$2);
        i += phrase.$1;
        continue;
      }
      final word = tokens[i];
      if (const {'eller', 'or', 'alternativt', 'alt'}.contains(word)) {
        or = terms.isNotEmpty;
      } else if (!_fillers.contains(word) &&
          (word.length > 2 || int.tryParse(word) != null)) {
        add(_term(word));
      }
      i++;
    }
    return terms;
  }

  static (int, SearchTerm)? _phrase(List<String> tokens, int at) {
    for (var length = _longestPhrase; length > 1; length--) {
      if (at + length > tokens.length) continue;
      final phrase = tokens.sublist(at, at + length).join(' ');
      final meaning = _phrases[phrase];
      if (meaning != null) {
        return (length, SearchTerm(phrase, words: [phrase], meaning: meaning));
      }
    }
    return null;
  }

  static SearchTerm _term(String word) {
    final lexicon = CodeLexiconProvider.lexicon;
    final meaning = _meaningOf(word);
    final freeFrom = meaning?.diet == null
        ? allergenFreeKey(word, lexicon)
        : null;
    return SearchTerm(
      word,
      words: [
        word,
        ...?_aliases[word] ?? _aliases[WordForms.stem(word)],
      ],
      meaning: freeFrom == null ? meaning : null,
      freeFrom: freeFrom,
      either: meaning == null && freeFrom == null ? _halves(word) : const [],
    );
  }

  static SearchMeaning? _meaningOf(String word) =>
      _phrases[word] ??
      (word.length > 3 ? _stems[WordForms.stem(word)] : null) ??
      switch (_stronger.matchAsPrefix(word)) {
        final m? => _meaningOf(word.substring(m.end)),
        _ => null,
      };

  static final _stronger = RegExp(
    '(?:super|jatte|mega|ultra|hyper|skit|extra|supra)(?=.{4})',
  );

  /// The ways a long word can be put together of two known parts: the "helg"
  /// and the "frukost" of "helgfrukost", the "nybörjar" of
  /// "nybörjarvänligt". The longest last part comes first.
  ///
  /// The last part may also be a word of [known]: "overnightoats".
  static List<List<SearchTerm>> parts(
    String word, [
    Set<String> known = const {},
  ]) {
    final ways = <List<SearchTerm>>[];
    for (var cut = 3; cut <= word.length - 3; cut++) {
      final end = word.substring(cut);
      final isFiller = _fillers.contains(end);
      final isFood = end.length > 3 && known.contains(end);
      if (!isFiller && !isFood && _phrases[end] == null) continue;
      final start = word.substring(0, cut);
      for (final first in {
        start,
        if (cut > 3 && start.endsWith('s')) start.substring(0, cut - 1),
      }) {
        if (isFiller && _meaningOf(first) == null) continue;
        ways.add([_term(first), if (!isFiller) _term(end)]);
      }
    }
    return ways;
  }

  /// "laxpasta" is also a pasta with lax, when what the word ends with is a
  /// kind of dish.
  static List<List<SearchTerm>> _halves(String word) {
    for (var cut = word.length - 3; cut >= 3; cut--) {
      final end = _phrases[word.substring(cut)];
      if (end == null || end.descriptive || end.tags.isEmpty) continue;
      var start = word.substring(0, cut);
      if (start.length > 4 && start.endsWith('s')) {
        start = start.substring(0, start.length - 1);
      }
      if (start.length < 3) continue;
      return [
        [_term(start), _term(word.substring(cut))],
      ];
    }
    return const [];
  }

  static const _many = 8;
  static const _upTo = {
    'max', 'hogst', 'under', 'inom', 'pa', 'ca', 'cirka', 'runt', 'ungefar', //
    'mindre', 'an', 'kortare', 'snabbare', 'upp', 'till', 'maximalt', 'som',
    'tar', 'bara', 'mest', 'in', 'within', 'less', 'than',
  };
  static const _atLeast = {'minst', 'over', 'mer', 'langre'};
  static const _minuteWords = {
    'min',
    'minut',
    'minuter',
    'minuters',
    'minutes',
  };
  static const _hourWords = {
    'h', 'tim', 'timme', 'timmar', 'timmes', 'timmars', 'hour', 'hours', //
    'timman',
  };
  static const _numbers = {
    'en': 1, 'ett': 1, 'tva': 2, 'tre': 3, 'fyra': 4, 'fem': 5, 'sex': 6, //
    'sju': 7, 'atta': 8, 'nio': 9, 'tio': 10, 'elva': 11, 'tolv': 12,
    'femton': 15, 'tjugo': 20, 'tjugofem': 25, 'trettio': 30,
    'trettiofem': 35, 'fyrtio': 40, 'fyrtiofem': 45, 'femtio': 50,
    'sextio': 60, 'nittio': 90, 'halv': 0,
  };
  static int? _number(String word) => int.tryParse(word) ?? _numbers[word];

  /// A time, with the words around it: "på max en halvtimme".
  static (int, SearchTerm?)? _minutes(List<String> tokens, int at) {
    var i = at;
    var least = false;
    while (i < tokens.length &&
        (_upTo.contains(tokens[i]) || _atLeast.contains(tokens[i]))) {
      if (_atLeast.contains(tokens[i])) least = true;
      i++;
    }
    if (i >= tokens.length) return null;
    int? minutes;
    var word = tokens[i];
    // "Kvart i sex" is when, not how long.
    if (word == 'kvart' &&
        i + 2 < tokens.length &&
        const {'i', 'over'}.contains(tokens[i + 1]) &&
        _number(tokens[i + 2]) != null) {
      return (i + 3 - at, null);
    }
    if (_number(word) != null &&
        i + 1 < tokens.length &&
        const {'halvtimme', 'kvart', 'timme', 'halv'}.contains(tokens[i + 1])) {
      i++;
      word = tokens[i];
    }
    final glued = RegExp(r'^(\d+)(min|minuter|h|tim)$').firstMatch(word);
    if (glued != null) {
      minutes = int.parse(glued[1]!) * (glued[2]!.startsWith('min') ? 1 : 60);
      i++;
    } else if (word == 'kvart') {
      minutes = 15;
      i++;
    } else if (word == 'trekvart') {
      minutes = 45;
      i++;
    } else if (word == 'halvtimme') {
      minutes = 30;
      i++;
    } else if (word == 'halv' &&
        i + 1 < tokens.length &&
        _hourWords.contains(tokens[i + 1])) {
      minutes = 30;
      i += 2;
    } else if (word == 'timme') {
      minutes = 60;
      i++;
    } else {
      final number = _number(word);
      if (number == null || number == 0 || i + 1 >= tokens.length) return null;
      var next = i + 1;
      var last = number;
      // "20-30 min", "en och en halv timme".
      if (tokens[next] == 'till' && next + 1 < tokens.length) next++;
      if (int.tryParse(tokens[next]) case final upper?) {
        last = upper;
        next++;
      }
      var half = false;
      if (next + 2 < tokens.length &&
          tokens[next] == 'och' &&
          _number(tokens[next + 1]) == 1 &&
          tokens[next + 2] == 'halv') {
        half = true;
        next += 3;
      }
      if (next >= tokens.length) return null;
      if (_minuteWords.contains(tokens[next])) {
        minutes = last;
      } else if (_hourWords.contains(tokens[next])) {
        minutes = last * 60 + (half ? 30 : 0);
      } else {
        return null;
      }
      i = next + 1;
    }
    return (
      i - at,
      SearchTerm(
        tokens.sublist(at, i).join(' '),
        meaning: least
            ? SearchMeaning('', minMinutes: minutes)
            : SearchMeaning('', maxMinutes: minutes),
      ),
    );
  }

  /// "max 5 ingredienser", and "till 6 personer", which only counts when
  /// nothing else is asked: a recipe can be made for any number.
  static (int, SearchTerm?)? _amount(List<String> tokens, int at) {
    var i = at;
    while (i < tokens.length &&
        (_upTo.contains(tokens[i]) || tokens[i] == 'for')) {
      i++;
    }
    // "lyxmiddag för två".
    if (at > 0 && i > at && i == tokens.length - 1) {
      return _number(tokens[i]) == null ? null : (i + 1 - at, null);
    }
    if (i + 1 >= tokens.length) return null;
    final number = _number(tokens[i]);
    if (number == null || number == 0) return null;
    final unit = tokens[i + 1];
    if (unit.startsWith('ingrediens')) {
      return (
        i + 2 - at,
        SearchTerm(
          tokens.sublist(at, i + 2).join(' '),
          meaning: SearchMeaning('', maxIngredients: number),
        ),
      );
    }
    if (unit.startsWith('pers') ||
        unit.startsWith('portion') ||
        const {'stycken', 'gaster', 'vuxna', 'manniskor'}.contains(unit)) {
      if (number >= _many) {
        return (
          i + 2 - at,
          SearchTerm(
            tokens.sublist(at, i + 2).join(' '),
            meaning: const SearchMeaning(
              '',
              minPortions: _many,
              tags: {'storkok'},
            ),
          ),
        );
      }
      final alone = at == 0 && i + 2 == tokens.length;
      return (
        i + 2 - at,
        alone ? SearchTerm(tokens.join(' '), portions: number) : null,
      );
    }
    return null;
  }
}

extension on SearchTerm {
  bool get isEither => words.isEmpty && either.isNotEmpty;
}
