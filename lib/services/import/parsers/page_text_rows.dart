/// Which lines of a page read as text can be left out of the ingredient list
/// (BUT-2629). A web page goes on after the recipe, and the line classifiers
/// pull any run of short lines ("Adress: …", a filter's options) into the
/// ingredients.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/utils/text/swedish_pluralization.dart';

/// **Safety hinge.** A line left out here is never read for allergens. So a
/// line goes only when it is itself recognisable as page text: never because
/// no word list knows it as food, and never because of where it stands. An
/// unknown word stays a row.
abstract final class PageTextRows {
  /// The indices in [lines] that are page text and not a row of the recipe.
  static Set<int> find(List<String> lines) {
    final places = {
      for (final line in lines) ?_labelled.firstMatch(line.trim())?.group(1),
    };
    return {
      for (var i = 0; i < lines.length; i++)
        if (!_amountAndUnit.hasMatch(lines[i]) &&
            (_isPageLine(lines[i]) ||
                _isContactLine(lines[i]) ||
                _isInContactCard(lines, i, places)))
          i,
      ..._authorLists(lines),
    };
  }

  /// Whether [line] states an amount the way a row does: "2 dl mjölk",
  /// "1 cup flour", "3 ägg".
  static bool isMeasuredRow(String line) {
    final text = line.trim();
    if (text.isEmpty || text.length > 100) return false;
    return _amountAndUnit.hasMatch(text) ||
        IngredientRowJudge.judge(text) == RowVerdict.ingredient ||
        (_leadingAmount.hasMatch(text) && namesFood(text));
  }

  /// Whether [line] is a row by its own form: it opens on an amount, and a
  /// unit or a known food follows. "87 kommentarer" does not.
  static bool opensWithAmountOfFood(String line) {
    final text = line.trim().replaceFirst(_bullet, '');
    return _leadingAmount.hasMatch(text) &&
        // "750 ml", "12 st": an amount of nothing.
        _letter.hasMatch(text.replaceFirst(_amountAndUnit, '')) &&
        !_price.hasMatch(text) &&
        isMeasuredRow(text);
  }

  /// "1 paket färska jumboräkor från fiskdisken, …": a row however long it is,
  /// since it opens on an amount and a unit, names food and is no sentence. A
  /// full stop is one's own when food is all it opens on: "2 dl blandade
  /// nötter som du hackar."
  static bool isLongRow(String line) {
    final text = line.trim().replaceFirst(_bullet, '');
    final lead = _leadingAmount.firstMatch(text);
    final amount = _amountAndUnit.firstMatch(text);
    return lead != null &&
        amount != null &&
        (amount.start < lead.end ||
            !_letter.hasMatch(text.substring(lead.end, amount.start))) &&
        namesFood(text) &&
        (BareFoodRow.opensOnFood(text) ||
            !text.endsWith('.') &&
                IngredientRowJudge.judge(text) != RowVerdict.step);
  }

  static final _letter = RegExp(r'\p{L}', unicode: true);

  static final _bullet = RegExp(r'^[•*–-]\s*');

  /// Whether [line] names a food the app's word lists know. A no means only
  /// that the lists do not know it, so it is never a reason to drop a row.
  static bool namesFood(String line) {
    final lower = line.toLowerCase().replaceAll(_putVerb, '');
    if (IngredientRowJudge.namesFood(lower) || _foreignFood.hasMatch(lower)) {
      return true;
    }
    final words = lower
        .split(_nonWord)
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
    for (var i = 0; i < words.length; i++) {
      for (var n = 1; n <= _longestName && i + n <= words.length; n++) {
        if (_isKnownFood(words.sublist(i, i + n).join(' '))) return true;
      }
    }
    return false;
  }

  static bool _isKnownFood(String phrase) =>
      _knownFoods.contains(phrase) ||
      _knownFoods.contains(SwedishPluralization.normalizeToSingular(phrase));

  /// Whether all of [line] is food the register names, with or without what
  /// it is for: "Hasselnötter", "Smör till formen", "Salt och peppar"
  /// (BUT-2636). Asked where nothing around the line vouches for it, so
  /// "Krämig räkpasta med dill" is a no.
  static bool isOnlyFood(String line) {
    final text = line.trim().replaceFirst(_bullet, '').toLowerCase();
    if (isSaltedFood(text)) return true;
    // "Lägg till sist" opens on the verb and not on the cut of meat.
    if (!_wordsOnly.hasMatch(text) || IngredientRowJudge.opensOnVerb(text)) {
      return false;
    }
    return _withoutPurpose(
      text,
    ).split(_listed).every((part) => _isFoodName(part.trim()));
  }

  /// "Salta jordnötter" is a row although it opens on a cooking verb.
  static bool isSaltedFood(String line) {
    final rest = _salted.firstMatch(line.trim().toLowerCase())?.group(1);
    return rest != null && isOnlyFood(rest);
  }

  static final _salted = RegExp(r'^salta\s+(\p{L}.*)$', unicode: true);

  static bool _isFoodName(String name) {
    if (_letter.allMatches(name).length <= 2) {
      return HeadingWordLists.isTwoLetterFood(name);
    }
    return _isKnownFood(
      name.split(_nonWord).where((w) => w.isNotEmpty).join(' '),
    );
  }

  static final _wordsOnly = RegExp(r'^[\p{L}\s,()/-]+$', unicode: true);
  static final _purpose = RegExp(r',?\s(?:till|för)\s');

  /// Cut by position: a pattern for the parenthesis takes seconds on a line of
  /// thousands of them.
  static String _withoutPurpose(String text) {
    var end = _purpose.firstMatch(text)?.start ?? text.length;
    final parenthesis = text.indexOf('(');
    if (text.endsWith(')') && parenthesis >= 0 && parenthesis < end) {
      end = parenthesis;
    }
    return text.substring(0, end).trimRight();
  }

  static final _listed = RegExp(r'\s*[,/]\s*|\s(?:och|eller|samt)\s');

  /// Whether [line] counts something to eat although no list may know it:
  /// "3 ägg", "2 nötkluster", "2 pumpernickel" (BUT-2636). A numbered step
  /// ("2 Stek fisken", "3 Klart") and a page's counters ("87 kommentarer",
  /// "21 december 2026") do not.
  static bool countsFood(String line) {
    final text = line.trim().replaceFirst(_bullet, '');
    final counted = _counted.firstMatch(text);
    // "8 bitar": an amount of nothing.
    if (counted == null ||
        !_letter.hasMatch(text.replaceFirst(_amountAndUnit, ''))) {
      return false;
    }
    final what = counted.group(1)!;
    // "1 r", "5 v": an amount and what a photo's reading left of a word.
    if (_letter.allMatches(what).length <= 2) {
      return HeadingWordLists.isTwoLetterFood(what);
    }
    if (IngredientRowJudge.opensOnVerb('$what ') ||
        IngredientRowJudge.hasInnerVerb(what) ||
        _countedOnPages.hasMatch(what.toLowerCase())) {
      return false;
    }
    // A step's number stands before a capital letter.
    return what[0] == what[0].toLowerCase() || isOnlyFood(what);
  }

  static final _counted = RegExp(
    r'^(?:(?:ca\.?|cirka|c:a|à)\s*)?(?:\d{1,3}(?:\s*[-–]\s*\d{1,3})?|[½¼¾⅓⅔⅛])\s+'
    r'(\p{L}[\p{L}-]*(?:\s[\p{L}-]+){0,2})$',
    caseSensitive: false,
    unicode: true,
  );

  /// Whole words, since "port", "min" and "mars" open names of food.
  static final _countedOnPages = RegExp(
    r'(?<!\p{L})(?:kommentar(?:er)?|röst(?:er)?|gilla|gillar|gillningar|'
    r'delning(?:ar)?|visning(?:ar)?|följare|inlägg|svar|betyg|omdömen?|'
    r'recension(?:er)?|recept|artik(?:el|lar)|bild(?:er)?|stjärn(?:a|or)|'
    r'pers|person(?:er)?|port|portion(?:er)?|sid(?:a|or|an)|steg|gång(?:er)?|'
    r'kr|kronor|poäng|kcal|kj|kalorier|grader|min|minut(?:er)?|tim|'
    r'timm(?:e|ar)|sek|sekund(?:er)?|dag(?:ar)?|veck(?:a|or)|månad(?:er)?|'
    r'år|sedan|januari|februari|mars|april|maj|juni|juli|augusti|september|'
    r'oktober|november|december)(?!\p{L})',
    unicode: true,
  );

  /// The rows a list with no heading over it opens with: the lines right over
  /// its first measured row at [first], up to and with the topmost that is a
  /// [BareFoodRow]. "Nougat" between "Räkor" and "2 dl grädde" is one of them
  /// although no list knows it. [endsList] says where the page above begins.
  /// A line that [isPartHeading] or is a [NeverFoodRows] never does: "räkor"
  /// over "Garnering" or "Sås:" is still a row. Such a line is itself in the
  /// answer when food stands over it, and the caller leaves it out or groups on
  /// it.
  /// Right under the title at [isTitle] a food no list knows ("zhoug") is a row
  /// when it opens in lower case, which a tagline does not.
  static Set<int> aboveFirstAmount(
    List<String> lines,
    int first, {
    required bool Function(int) endsList,
    required bool Function(String) isPartHeading,
    required bool Function(int) isTitle,
  }) {
    final rows = <int>{};
    final unknown = <int>[];
    for (var i = first - 1; i >= 0; i--) {
      final text = lines[i].trim();
      // "***" stands between rows too.
      if (!_letter.hasMatch(text) && !text.contains(_digit)) continue;
      if (NeverFoodRows.isLabel(text)) continue;
      if (NeverFoodRows.matches(text)) {
        unknown.add(i);
        continue;
      }
      if (isTitle(i)) {
        rows.addAll(
          unknown.where(
            (u) =>
                _opensInLowerCase(lines[u].trim()) &&
                !NeverFoodRows.matches(lines[u]) &&
                !isPartHeading(lines[u]),
          ),
        );
        break;
      }
      if (endsList(i)) break;
      if (isPartHeading(text)) {
        rows.addAll(unknown);
        unknown
          ..clear()
          ..add(i);
        continue;
      }
      if (BareFoodRow.matches(text) ||
          // "Räkor, grädde och dill, vad gott!" is said to the reader.
          (BareFoodRow.opensOnFood(text) && !_sentenceMark.hasMatch(text))) {
        rows.addAll([...unknown, i]);
        unknown.clear();
      } else if (_shortName.hasMatch(text) || _couldBeFoodRow(text)) {
        unknown.add(i);
      } else {
        break;
      }
    }
    return rows;
  }

  /// "Vit choklad med nötter": a row under a row, and a dish under a title.
  static bool _couldBeFoodRow(String text) =>
      text.split(' ').length <= 5 &&
      !_sentenceMark.hasMatch(text) &&
      !IngredientRowJudge.opensOnVerb(text) &&
      !IngredientRowJudge.hasInnerVerb(text) &&
      namesFood(text);

  static final _sentenceMark = RegExp(r'[.!?:]$');
  static final _digit = RegExp(r'\d');

  static bool _opensInLowerCase(String text) =>
      text[0] == text[0].toLowerCase();

  static final _shortName = RegExp(
    r'^\p{L}[\p{L}-]*(?:\s[\p{L}-]+){0,2}$',
    unicode: true,
  );

  // The word lists find "ägg" in it.
  static final _putVerb = RegExp(
    r'(?<!\p{L})lägg(?:a|er|s|as)?(?!\p{L})',
    unicode: true,
  );

  static const _longestName = 4;

  /// The register's names, spelled the way [namesFood] cuts a line.
  static final Set<String> _knownFoods = {
    for (final name in KnownIngredients.all)
      name.toLowerCase().split(_nonWord).where((w) => w.isNotEmpty).join(' '),
  };

  static final _nonWord = RegExp(r'[^\p{L}\p{N}%]+', unicode: true);

  static final _foreignFood = RegExp(
    r'melk|mælk|milk|egg|æg|hvete|hvede|wheat|flour|nøtt|nød|almond|cashew|'
    r'pistachio|pecan|reke|reje|shrimp|prawn|crab|lobster|mussel|oyster|squid|'
    r'sennep|mustard|skalldyr|skaldyr|tofu|sesame|tahini|celery|fish|salmon|'
    r'anchov|cheese|butter|cream|yogurt|bread|barley|'
    // "nut" ends "minut", and the short words sit inside longer ones.
    r'(?<!mi)nuts?(?!\p{L})|(?<!\p{L})(?:soy|rye)(?!\p{L})',
    unicode: true,
  );

  static final _amountAndUnit = RegExp(
    r'(?:\d|[½¼¾⅓⅔⅛])\s*(?:dl|cl|ml|l|liter|kg|hg|g|gram|msk|tsk|krm|st|'
    r'ask|askar|tub|tuber|burk|burkar|pkt|paket|förp|påse|påsar|klyfta|'
    r'klyftor|nypa|knippe|skiva|skivor|bit|bitar|cups?|oz|tbsp|tsp|lbs?|'
    r'pounds?|ounces?|cloves?)(?![\p{L}\p{N}])',
    caseSensitive: false,
    unicode: true,
  );

  static final _leadingAmount = RegExp(
    r'^(?:(?:ca\.?|cirka|c:a|à)\s*)?(?:\d|[½¼¾⅓⅔⅛])',
    caseSensitive: false,
  );

  /// A line that is, as a whole, a site's own menu word, button or heading.
  static bool _isPageLine(String line) {
    final lower = line.trim().toLowerCase();
    return _pageWords.contains(lower) ||
        NeverFoodRows.isLabel(lower) ||
        _skipLink.hasMatch(lower) ||
        _counter.hasMatch(lower) ||
        _price.hasMatch(line.trim()) ||
        HeadingWordLists.isPageFurniture(lower) ||
        HeadingWordLists.recipeTrailerKind(lower) == RecipeTrailerKind.end;
  }

  /// Whole lines only, and no word that also names something to eat or
  /// drink: "Dryck" and "Tillbehör" are left out of the set on purpose.
  static const _pageWords = {
    'meny',
    'navigation',
    'hem',
    'startsida',
    'recept',
    'alla recept',
    'artiklar',
    'nyheter',
    'nyhetsbrev',
    'nyhetsbrevet',
    'kokböcker',
    'produkter',
    'våra produkter',
    'alla varor',
    'extrapriser',
    'kategorier',
    'inspiration',
    'tv-program',
    'om oss',
    'för företag',
    'kontakt',
    'kontakta oss',
    'kundservice',
    'kundtjänst',
    'vanliga frågor och svar',
    'karriär',
    'annonsera',
    'logga in',
    'filtrera',
    'nollställ alla filter',
    'alla',
    'gör som',
    // A recipe card's difficulty.
    'enkel',
    'lätt',
    'medel',
    'medelsvår',
    'svår',
    'avancerad',
    'minska',
    'öka',
    'portioner',
    'antal portioner',
    'håll skärmen tänd',
    'lägg i inköpslista',
    'lägg i inköpslistan',
    'skribent',
    'skribenter',
    'cookies',
    'cookiepolicy',
    'cookie-inställningar',
    'om cookies',
    'integritetspolicy',
    'personuppgiftspolicy',
    'användarvillkor',
    'allmänna användarvillkor',
    'facebook',
    'instagram',
    'youtube',
    'tiktok',
    'pinterest',
    'linkedin',
    'twitter',
  };

  static final _skipLink = RegExp(r'^skip to [a-z ]+$');

  /// A number or a sign alone. Not every line without letters: an emoji can
  /// stand for a food.
  static final _counter = RegExp(r'^[\d\s.,:+/()–-]+$');

  /// "24,95 kr", "49,90 kr/kg", "3,95 krNuvarande pris". Not "2 kr salt",
  /// which is a misread "krm".
  static final _price = RegExp(
    r'^\d[\d\s.,]*kr(?=$|\s*/|\p{Lu})',
    unicode: true,
  );

  static bool _isContactLine(String line) {
    final text = line.trim();
    return _contactLabel.hasMatch(text) ||
        _account.hasMatch(text) ||
        _webAddress.hasMatch(text) ||
        _email.hasMatch(text);
  }

  static final _contactLabel = RegExp(
    r'^(?:adress|instagram|facebook|tiktok|youtube|webb|webbplats|webbsida|'
    r'hemsida|e-?post|e-?mail|telefon)\s*:\s*\S',
    caseSensitive: false,
  );
  static final _account = RegExp(r'^@[\w.]+$');

  /// Only with a scheme or "www": a full stop with no space after it ("t.ex",
  /// "salt.peppar") has the shape of a bare domain.
  static final _webAddress = RegExp(
    r'^(?:https?://|www\.)\S+$',
    caseSensitive: false,
  );
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[a-z]{2,}$');

  /// "Namn: …", "Typ: …" and "Plats: …" joined to a contact line by nothing
  /// but other labelled lines, and the place's name alone above them.
  static bool _isInContactCard(
    List<String> lines,
    int i,
    Set<String> places,
  ) {
    final text = lines[i].trim();
    final isName = places.contains(text);
    if (!isName && !_labelled.hasMatch(text)) return false;
    bool contact(int step) {
      for (var at = i + step; at >= 0 && at < lines.length; at += step) {
        final other = lines[at].trim();
        if (!_labelled.hasMatch(other)) return false;
        if (_contactLabel.hasMatch(other)) return true;
      }
      return false;
    }

    return contact(1) || (!isName && contact(-1));
  }

  static final _labelled = RegExp(
    r'^(?:adress|instagram|facebook|tiktok|youtube|webb|webbplats|webbsida|'
    r'hemsida|e-?post|e-?mail|telefon|namn|typ|plats)\s*:\s*(\S.*)$',
    caseSensitive: false,
  );

  /// The names a recipe filter lists between "Skribent" and "Visa alla
  /// författare". Both ends and every line between must fit, or none goes.
  static Set<int> _authorLists(List<String> lines) {
    final found = <int>{};
    for (var i = 0; i < lines.length; i++) {
      if (!_authorHeading.hasMatch(lines[i].trim())) continue;
      final names = <int>[];
      for (var at = i + 1; at < lines.length; at++) {
        final text = lines[at].trim();
        if (text.isEmpty || text.toLowerCase() == 'alla') continue;
        if (_authorEnd.hasMatch(text)) {
          found.addAll(names);
          break;
        }
        if (!_personName.hasMatch(text) || namesFood(text)) break;
        names.add(at);
      }
    }
    return found;
  }

  static final _authorHeading = RegExp(
    r'^(?:skribent|skribenter|författare)\s*:?$',
    caseSensitive: false,
  );
  static final _authorEnd = RegExp(
    r'^visa (?:alla|fler) (?:skribenter|författare)$',
    caseSensitive: false,
  );
  static final _personName = RegExp(
    r'^\p{Lu}[\p{L}-]+(?: \p{Lu}[\p{L}-]+){1,3}$',
    unicode: true,
  );
}
