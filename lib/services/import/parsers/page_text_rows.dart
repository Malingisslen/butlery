/// Which lines of a page read as text can be left out of the ingredient list
/// (BUT-2629). A web page goes on after the recipe, and the line classifiers
/// pull any run of short lines ("Adress: …", a filter's options) into the
/// ingredients.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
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
        final phrase = words.sublist(i, i + n).join(' ');
        if (_knownFoods.contains(phrase) ||
            _knownFoods.contains(
              SwedishPluralization.normalizeToSingular(phrase),
            )) {
          return true;
        }
      }
    }
    return false;
  }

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
    r'^(?:ca\.?\s*)?(?:\d|[½¼¾⅓⅔⅛])',
    caseSensitive: false,
  );

  /// A line that is, as a whole, a site's own menu word, button or heading.
  static bool _isPageLine(String line) {
    final lower = line.trim().toLowerCase();
    return _pageWords.contains(lower) ||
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
    // A recipe card's difficulty and meal.
    'enkel',
    'lätt',
    'medel',
    'medelsvår',
    'svår',
    'avancerad',
    'frukost',
    'brunch',
    'lunch',
    'middag',
    'mellanmål',
    'förrätt',
    'förrätter',
    'varmrätt',
    'varmrätter',
    'huvudrätt',
    'huvudrätter',
    'efterrätt',
    'efterrätter',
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
