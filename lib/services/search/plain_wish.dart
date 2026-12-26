import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_words.dart';
import 'package:butlery/services/search/refusal_reader.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/said_of_food.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/side_food.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/tagging/config/compound_suffixes.dart';
import 'package:butlery/services/tagging/config/cuisine_config.dart';

/// Whether a text that names a food people are allergic to is plainly a wish
/// for it (BUT-2652).
///
/// "Räkor utgår", "räkor kliar" and "usch räkor" say no without a word for no,
/// and there are more such ways than can be listed. So the words that may
/// stand beside the food are listed instead (`PlainWords`), and any other word
/// is asked about. The menu reads fish the same way (`fish_wish.dart`). Do not
/// list a word that can say something bad about a food ("ger", "får", "gör").
/// Pure.
class PlainWish {
  const PlainWish._();

  /// The first word of [text] that may say no to the food, or null when every
  /// word is plain or no such food is named. Any other food counts too in a
  /// clause that says something of it (`SaidOfFood`): "kiwi svider".
  static String? unknownIn(String text, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    final parts = SaidOfFood.cut(text);
    final words = [for (final raw in parts) WishText.fold(raw)];
    final hasRisk = words.any((w) => isRiskFood(w, nouns));
    if (!hasRisk && !words.any((w) => isFood(w, nouns))) return null;

    bool isDay(int at) =>
        at < parts.length &&
        lexicon.of(LexiconCategory.dayNames).containsKey(parts[at]);
    bool isCalendar(int at) =>
        _calendar.any((c) => lexicon.of(c).containsKey(parts[at]));
    // A word like a verb of now right after a food may say what the food does,
    // so it is not taken for another form of a plain word: "broccoli gasar".
    bool isPlainAt(int at) => _isPlainWord(
      words[at],
      nouns,
      asWritten:
          at > 0 &&
          _verbLike.hasMatch(words[at]) &&
          !_startsAt(words, at + 1, const {'vi', 'jag'}) &&
          isFood(words[at - 1], nouns),
    );
    bool isKnown(int at) =>
        isPlainAt(at) || PlainWords.made.contains(words[at]) || isCalendar(at);
    final said = SaidOfFood(
      words,
      isFood: (word) => isFood(word, nouns),
      isKnown: isKnown,
      isAmount: (at) => isCalendar(at) || WishText.isTimeWord(words[at]),
    );
    if (said.unread() case final at?) return parts[at];

    var i = 0;
    while (i < words.length) {
      if (!hasRisk && !said.isSentence(i)) {
        i++;
        continue;
      }
      if (_saysMore(parts, words, i, nouns, isDay)) return parts[i];
      final phrase = _phraseAt(words, i);
      if (phrase > 0) {
        i += phrase;
        continue;
      }
      final isPlain =
          words[i] == ',' ||
          isPlainAt(i) ||
          WishText.isTimeWord(words[i]) && _isAboutTime(words, i) ||
          isAllergyWord(parts[i], lexicon) ||
          RefusalReader.isNo(words[i], lexicon) ||
          isCalendar(i) ||
          !hasRisk && SaidOfFood.isDoneByUs(words, i) ||
          words[i] == 'far' && _startsAt(words, i + 1, _guests) ||
          const {'istallet', 'stallet'}.contains(words[i]) &&
              !words.skip(i + 1).take(3).any((w) => isRiskFood(w, nouns)) ||
          _swap.contains(words[i]) && _swapsTo(words, i, nouns, isDay);
      if (!isPlain) return parts[i];
      i++;
    }
    return null;
  }

  /// Whether the folded [word] is a food or a dish named after one.
  static bool isFood(String word, Map<String, String> nouns) =>
      RefusalWords.isFood(word, nouns) || isRiskFood(word, nouns);

  /// A food someone may be ill from. Meat and pork are left out: the menu's
  /// lexicon counts them among the allergens, but they are only disliked.
  static bool isRiskFood(String word, Map<String, String> nouns) {
    final allergen = DeniedFood.allergenOf(word, nouns);
    return allergen != null && !DeniedFood.isNoAllergen(allergen) ||
        _seafood.contains(word) ||
        _unnamed.contains(word) ||
        SideFood.isRarelyWished(word, nouns) ||
        _isDishOfRisk(word, nouns);
  }

  /// "laxpasta", "torskgratäng", "ostpaj".
  static bool _isDishOfRisk(String word, Map<String, String> nouns) {
    for (var cut = 3; cut <= word.length - 3; cut++) {
      final start = word.substring(0, cut);
      final food = start.length > 4 && start.endsWith('s')
          ? start.substring(0, start.length - 1)
          : start;
      if (!_seafood.contains(start) &&
          !_seafood.contains(food) &&
          !SideFood.isRarelyWished(food, nouns)) {
        continue;
      }
      final end = word.substring(cut);
      if (_dishEnds.contains(end) || SearchTerms.knows(end)) return true;
    }
    return false;
  }

  /// Fish, shellfish, soy and gluten under a name that does not say so.
  static const _unnamed = {
    'sushi', 'sashimi', 'nigiri', 'maki', 'ceviche', 'poke', 'pokebowl', //
    'bouillabaisse', 'paella', 'tofu', 'tofun', 'tempeh', 'edamame',
    'seitan',
  };

  static final _verbLike = RegExp(r'[ae]r$');

  static bool _isPlainWord(
    String word,
    Map<String, String> nouns, {
    required bool asWritten,
  }) =>
      !PlainWords.isBite(word) &&
      !_endsInBite(word, nouns) &&
      (PlainWords.other.contains(word) ||
          PlainWords.adjectives.contains(word) ||
          PlainWords.praise.contains(word) ||
          PlainWords.served.contains(word) ||
          PlainWords.places.contains(word) ||
          PlainWords.shapes.contains(word) ||
          PlainWords.isMade(word, _isFoodStart) ||
          PlainWords.isInVocabulary(word) &&
              (!asWritten || SearchTerms.isWritten(word)) ||
          _ingredients.contains(word) ||
          RefusalWords.isFood(word, nouns) && !_endsUnknown(word, nouns) ||
          !asWritten &&
              _wordForms(word).any(
                (form) => _ingredients.contains(form) || _isCompound(form),
              ));

  /// "nötkris", "räkrisk".
  static bool _endsInBite(String word, Map<String, String> nouns) =>
      PlainWords.bite.any(
        (end) =>
            end.length > 3 &&
            word.length > end.length + 2 &&
            word.endsWith(end) &&
            DeniedFood.allergenNamed(
                  word.substring(0, word.length - end.length),
                  nouns,
                ) !=
                null,
      );

  /// Words that are plain on their own but say no together: "låt bli räkor"
  /// beside "lat", which is easy cooking, and "hellre kyckling än räkor".
  static bool _saysMore(
    List<String> parts,
    List<String> words,
    int i,
    Map<String, String> nouns,
    bool Function(int at) isDay,
  ) =>
      i + 1 < words.length &&
          isRiskFood(words[i + 1], nouns) &&
          _isMaybeNo(parts[i]) ||
      parts[i].startsWith('låt') ||
      // "Räkor åt gästerna", but not "ägg som måste gå åt".
      parts[i] == 'åt' &&
          !(i > 0 && const {'ga', 'gar'}.contains(words[i - 1])) &&
          !_startsAt(words, i + 1, _family) ||
      // "rensas" and "avvisas", which look like a sauce once folded.
      parts[i].endsWith('sas') &&
          parts[i].length > 3 &&
          (parts[i].length < 7 ||
              !_isBeforeSauce(words[i].substring(0, words[i].length - 3))) ||
      parts[i].startsWith('stör') && parts[i] != 'större' ||
      words[i].startsWith('trott') &&
          (words[i].startsWith('trottn') ||
              _startsAt(words, i + 1, const {'pa', 'av'})) ||
      // The menu has taken "mycket" out of "för mycket räkor".
      words[i] == 'for' &&
          (i + 1 == words.length ||
              _startsAt(words, i + 1, _much) ||
              isRiskFood(words[i + 1], nouns)) ||
      words[i] == 'bara' && _startsAt(words, i + 1, const {'om'}) ||
      words[i] == 'klar' && _startsAt(words, i + 1, const {'med'}) ||
      // "Räkor räcker nu" and "det räcker med räkor".
      words[i] == 'racker' && !_startsAt(words, i + 1, const {'till'}) ||
      // "Bli av med räkorna", "göra sig av med räkorna".
      words[i] == 'av' && _startsAt(words, i + 1, const {'med'}) ||
      words[i] == 'mot' && !words.take(i).any(_swap.contains) ||
      // "Se upp med nötter".
      words[i] == 'se' && _startsAt(words, i + 1, const {'upp'}) ||
      words[i] == 'hej' && _startsAt(words, i + 1, const {'da'}) ||
      // A smell is a complaint unless it is a good one.
      words[i] == 'doftar' &&
          words.any((w) => isRiskFood(w, nouns)) &&
          !_startsAt(words, i + 1, PlainWords.praise) ||
      _whenAway(words, i) && words.any((w) => isRiskFood(w, nouns)) ||
      words[i] == 'passar' && !_isFitting(words, i, nouns, isDay) ||
      words[i] == 'lat' && _startsAt(words, i + 1, const {'bli'}) ||
      words[i] == 'an' &&
          words.skip(i + 1).take(2).any((w) => isRiskFood(w, nouns));

  /// Whether [word], right before a food someone may be ill from, is more
  /// likely a no with a slip than the word it is: "igen nötter" for "ingen
  /// nötter", "jä nötter" for "nä nötter".
  static bool _isMaybeNo(String word) =>
      _noAsOtherWord.contains(word) ||
      _pair.hasMatch(word) && !_twoLetters.contains(word);

  static final _pair = RegExp(r'^[a-zåäö]{2}$');

  /// Words one letter from a no that nobody puts before a food.
  static const _noAsOtherWord = {
    'igen', 'hej', 'nät', 'vinga', 'kippa', 'kippar', 'varen', 'varmen', //
    'varren', 'batar', 'datar', 'hetar', 'havar', 'jää',
  };

  static const _twoLetters = {
    'av', 'ha', 'en', 'då', 'da', 'så', 'sa', 'på', 'pa', 'vi', 'ni', 'du', //
    'de', 'är', 'ar', 'år', 'åt', 'at', 'få', 'fa', 'ge', 'gå', 'ga', 'se',
    'ta', 'te', 'nu', 'ny', 'ju', 'ja', 'jo', 'ok', 'om', 'ur', 'ca', 'kl',
    'st', 'dl', 'cl', 'ml', 'kg', 'gr', 'öl', 'rå', 'ra', 'tu', 'vs', 'ev',
    'ah', 'åh', 'oh', 'ex', 'in', 'ät', 'er', 'al', 'mm',
  };

  /// "Räkor när barnen är hos farmor": the food waits until someone is away.
  /// "Fisk när mamma är hemma" is not asked about, since "fiskpinnar när
  /// barnen är hemma" says the same and refuses nothing.
  static bool _whenAway(List<String> words, int i) {
    if (!const {'nar', 'om', 'medan'}.contains(words[i])) return false;
    if (_startsAt(words, i + 1, const {'vi', 'jag', 'alla', ','})) return false;
    final are = words.indexOf('ar', i);
    return are > i + 1 &&
        are < i + 4 &&
        !words.sublist(i, are).contains(',') &&
        (_startsAt(words, are + 1, const {'borta'}) ||
            _startsAt(words, are + 1, const {'hos'}) &&
                !_startsAt(words, are + 2, const {'oss', 'mig'}));
  }

  /// "Räkor passar bra" and "lax passar på fredag", where the food is what
  /// fits, but not "passar på räkorna".
  static bool _isFitting(
    List<String> words,
    int i,
    Map<String, String> nouns,
    bool Function(int at) isDay,
  ) {
    if (_startsAt(words, i + 1, _fitting)) return true;
    if (i == 0) return false;
    if (words[i - 1] == 'som') return true;
    if (!isFood(words[i - 1], nouns)) return false;
    // "Räkor passar alla vuxna" may leave the children out.
    final next = _startsAt(words, i + 1, _fittingFood) ? i + 2 : i + 1;
    if (_startsAt(words, next, const {'pa'})) return isDay(next + 1);
    return next == i + 2 &&
        (next == words.length || _startsAt(words, next, const {','}));
  }

  static bool _startsAt(List<String> words, int i, Set<String> any) =>
      i < words.length && any.contains(words[i]);

  /// "0 räkor" and "räkor över" are not.
  static bool _isAboutTime(List<String> words, int i) =>
      words[i] != '0' &&
      (words[i] != 'over' ||
          i + 1 < words.length && int.tryParse(words[i + 1]) != null);

  static const _much = {
    ',',
    'mycket',
    'ofta',
    'manga',
    'dyrt',
    'dyra',
    'starkt',
  };
  static const _fitting = {'till', 'med', 'for', 'bra', 'fint', 'ihop'};

  /// What may end the clause, or stand before a day, when the food is what fits. "Räkor passar ikväll"
  /// may leave out "jag", so it is asked about.
  static const _fittingFood = {
    'oss', 'alla', 'barnen', 'perfekt', 'bast', 'utmarkt', //
    'alltid',
  };
  static const _family = {'barnen', 'barn', 'mig', 'oss', 'alla', 'familjen'};
  static const _guests = {'gaster', 'besok'};
  static const _swap = {'byt', 'byta', 'byter'};

  /// "byt tisdag till räkor", but not "byt räkor mot tofu" or "räkor, byt".
  static bool _swapsTo(
    List<String> words,
    int i,
    Map<String, String> nouns,
    bool Function(int at) isDay,
  ) {
    final food = words.indexWhere((w) => isRiskFood(w, nouns), i);
    final to = words.indexWhere(const {'till', 'mot'}.contains, i);
    if (food != -1) return to != -1 && to < food;
    return isDay(i + 1) || !words.take(i).any((w) => isRiskFood(w, nouns));
  }

  static final Set<String> _seafood = {
    for (final name in KnownIngredients.seafood)
      if (!name.contains(' ')) WishText.fold(WishText.plain(name)),
  };

  /// Whether the folded [word] is no food itself but one letter away from a
  /// nut or a seafood: "räkkor", "mandlel".
  static bool isNearRiskFood(String word) =>
      word.length > 4 &&
      !_ingredients.contains(word) &&
      !SearchTerms.knows(word) &&
      _seafood
          .followedBy(_nuts)
          .any(
            (food) => food.length > 4 && DeniedFood.distance(word, food) == 1,
          );

  static final Set<String> _nuts = {
    for (final name in KnownIngredients.nutsAndSeeds)
      if (!name.contains(' ')) WishText.fold(WishText.plain(name)),
  };

  static const _calendar = [
    LexiconCategory.numbers,
    LexiconCategory.mealStems,
    LexiconCategory.dayNames,
  ];

  static final Set<String> _ingredients = {
    ...RefusalWords.known,
    ...SearchTerms.foods,
    for (final group in [
      KnownIngredients.nutsAndSeeds,
      KnownIngredients.sweeteners,
      KnownIngredients.baking,
      KnownIngredients.beverages,
      KnownIngredients.eggs,
      KnownIngredients.bread,
      KnownIngredients.other,
      for (final cuisine in CuisineConfig.cuisines) ...[
        cuisine.titleKeywords,
        cuisine.ingredientKeywords,
      ],
    ])
      for (final name in group)
        if (!name.contains(' ')) WishText.fold(WishText.plain(name)),
  };

  /// "mjölkbantar", "nötavvisande": the word starts with the food and goes on
  /// with something that is neither a food, a dish nor an ending.
  static bool _endsUnknown(String word, Map<String, String> nouns) {
    if (DeniedFood.allergenOf(word, nouns) == null ||
        DeniedFood.allergenNamed(word, nouns) != null) {
      return false;
    }
    for (var cut = 3; cut <= word.length - 3; cut++) {
      final end = word.substring(cut);
      final start = word.substring(0, cut);
      if (DeniedFood.allergenNamed(start, nouns) == null) continue;
      if (_ingredients.contains(end) && !PlainWords.bite.contains(end) ||
          _dishEnds.contains(end) ||
          PlainWords.made.contains(end) ||
          PlainWords.isInVocabulary(end)) {
        return false;
      }
    }
    if (_wordForms(word).any(_isCompound)) return false;
    return word.length > 5;
  }

  static final _dishEnds = {
    ...CompoundSuffixes.extendedEndings,
    'pinnar', 'pinne', 'rora', 'roran', 'bitar', 'stuvning', 'pudding', //
    'choklad', 'sticks', 'fylld', 'fyllda', 'fyllning', 'spett', 'spad',
    'marinerad', 'marinerat', 'marinerade', 'bakad', 'bakat', 'bakade',
    'filea', 'filer', 'baserad', 'baserat', 'biffar', 'plattar', 'nuggets',
    'dipp',
    'kram',
    'topping',
    'crisp',
    'glaze',
    'marinad',
    'stjartar',
    'strips',
  };

  static int _phraseAt(List<String> words, int at) {
    for (var length = SearchTerms.longestPhrase; length > 1; length--) {
      if (at + length > words.length) continue;
      final phrase = words.sublist(at, at + length).join(' ');
      if (PlainWords.isInVocabulary(phrase)) {
        return length;
      }
    }
    return 0;
  }

  /// "dillsås", "saffransgryta": both parts are known, so "magsyra" is not.
  static bool _isCompound(String word) {
    for (var cut = 2; cut <= word.length - 3; cut++) {
      final end = word.substring(cut);
      final start = word.substring(0, cut);
      if ((_ingredients.contains(end) || _dishEnds.contains(end)) &&
          !PlainWords.bite.contains(end) &&
          (PlainWords.prefixes.contains(start) || _isFoodStart(start))) {
        return true;
      }
    }
    return false;
  }

  /// [word], and without the ending of "grädden", "osten" and "såserna".
  static Iterable<String> _wordForms(String word) => [
    word,
    for (final ending in const ['n', 'en', 'na', 'erna', 'r', 'ar', 'er'])
      if (word.length > ending.length + 2 && word.endsWith(ending))
        word.substring(0, word.length - ending.length),
  ];

  static bool _isBeforeSauce(String start) =>
      PlainWords.prefixes.contains(start) || _isFoodStart(start);

  static bool _isFoodStart(String start) {
    final food = start.endsWith('s') && start.length > 4
        ? start.substring(0, start.length - 1)
        : start;
    return start.length > 2 &&
        (_ingredients.contains(start) ||
            _ingredients.contains(food) ||
            RefusalWords.stems.contains(food));
  }
}
