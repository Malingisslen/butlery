import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/free_words.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/recipe_text.dart';
import 'package:butlery/services/search/search_note.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/side_food.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/search/word_forms.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_display_utils.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// The one rule every recipe search box in the app uses, so a recipe found in
/// the recipe list is also found when adding to the weekly menu.
///
/// A query that says no to something ("kaka utan nötter") is read as a demand
/// on the recipe, never as words to look for: the word search found exactly
/// the dishes with nuts (BUT-2628).
class RecipeSearchMatcher {
  RecipeSearchMatcher._();

  static List<Recipe> filter(List<Recipe> recipes, String query) {
    _notes.remove(query);
    final reading = _reading(query);
    // A copy either way: callers sort the result in place.
    if (reading.terms == null) return List.of(recipes);
    // The name of a cookbook or a person means just theirs, but a cookbook
    // called "Glutenfritt" is no word on what is free from gluten.
    if (reading.isPlain) {
      final names = _namesIn(reading.asTitle);
      final named = recipes
          .where((r) => names.any(RecipeText.of(r).isNamed))
          .toList();
      if (named.isNotEmpty) return named;
    }
    final heard = _withoutNoise(recipes, reading);
    final found = recipes.where(heard.test).toList();
    if (found.isNotEmpty || reading.unclear != null) return found;
    final near = _nearest(recipes, heard);
    if (near == null) return found;
    if (_notes.length > 8) _notes.remove(_notes.keys.first);
    _notes[query] = near.note.asWritten(query, near.found);
    return near.found;
  }

  /// "räkor och glutenfritt" may refuse both, so such a search is not widened.
  static bool _namesAllergenBesideDemand(_Reading reading) {
    final terms = reading.terms!;
    if (reading.wish == null && !terms.any((t) => t.freeFrom != null)) {
      return false;
    }
    final nouns = DeniedFood.allergenNouns(CodeLexiconProvider.lexicon);
    return terms.any(
      (t) =>
          t.freeFrom == null &&
          t.meaning?.diet == null &&
          _namesAllergen(t, nouns),
    );
  }

  static bool _namesAllergen(SearchTerm term, Map<String, String> nouns) => [
    term.said,
    ...term.words,
  ].any((word) => DeniedFood.allergenOf(word, nouns) != null);

  /// In a sentence, a word no recipe is about ("helt veganskt till kvällen")
  /// says nothing, though some step has it.
  static _Reading _withoutNoise(List<Recipe> recipes, _Reading reading) {
    final terms = reading.terms!;
    if (reading.fixed || terms.length < 2) return reading;
    if (_namesAllergenBesideDemand(reading)) return reading;
    final lexicon = CodeLexiconProvider.lexicon;
    final kept = [
      for (final term in terms)
        if (!term.isPlainWord ||
            term.words.isEmpty ||
            term.either.isNotEmpty ||
            isAllergyWord(term.said, lexicon) ||
            recipes.any((r) => term.words.any(RecipeText.of(r).isAbout)) ||
            !recipes.any((r) => RecipeText.meets(r, term)))
          term,
    ];
    return kept.isEmpty || kept.length == terms.length
        ? reading
        : reading.withTerms(kept);
  }

  static bool matches(Recipe recipe, String query) {
    final reading = _reading(query);
    return reading.terms == null || reading.test(recipe);
  }

  // One query, or each word of a wish, is asked about every recipe in the
  // library, so the latest readings are kept.
  static final _readings = <String, _Reading>{};
  // A list on another screen is searched while the first one still stands, so
  // more than the latest note is kept.
  static final _notes = <String, SearchNote>{};

  /// The words of a no in [query] that could not be read, or null. To be shown
  /// where nothing was found.
  static String? unclear(String query) => _reading(query).unclear;

  /// What the latest [filter] for [query] did to find anything, or null when
  /// the recipes meet all of it.
  static SearchNote? noteFor(String query) => _notes[query];

  static _Reading _reading(String query) {
    final known = _readings[query];
    if (known != null) return known;
    if (_readings.length > 16) _readings.remove(_readings.keys.first);
    return _readings[query] = _read(query);
  }

  static _Reading _read(String query) {
    final typed = queryWords(query);
    if (typed.isEmpty) return _Reading(null);
    final lexicon = CodeLexiconProvider.lexicon;
    final (text, said) = _history(
      FreeWords.withCondition(
        FreeWords.join(query.replaceAllMapped(_notVery, (m) => '${m[1]} ')),
        (rest) =>
            TypedWish.saysNo(rest, lexicon) ||
            !SearchTerms.read(rest).every((term) => term.isDescriptive),
      ),
    );
    final asTitle = typed.join(' ');
    final nouns = DeniedFood.allergenNouns(lexicon);
    final beside = FreeWords.unclearBeside(
      text,
      (word) =>
          allergenFreeKey(word, lexicon) == null &&
          (SearchTerms.read(word).any((term) => _namesAllergen(term, nouns)) ||
              SideFood.isRarelyWished(WishText.fold(word), nouns)),
    );
    if (!TypedWish.saysNo(text, lexicon)) {
      final unsure = TypedWish.read(text, lexicon).unclear;
      final unread = PlainWish.unknownIn(text, lexicon);
      // "smör, nötfritt", but not "ost och glutenfritt": that is a dish with
      // cheese and without gluten, as "räkor och glutenfritt" is.
      final refused =
          unsure != null &&
              SideFood.isRarelyWished(WishText.fold(unsure), nouns) &&
              !FreeWords.isAskedFor(text, unsure)
          ? unsure
          : null;
      return _Reading(
        [...said, ...SearchTerms.read(text)],
        asTitle: asTitle,
        unclear: beside ?? _unknownFreeFrom(text, lexicon) ?? unread ?? refused,
        // A word the search skips would leave "jag dör av jordnötter" a search
        // for peanuts, and a "0" is a number in every recipe.
        asks:
            beside != null ||
            refused != null ||
            unread != null &&
                (unread == '0' || SearchTerms.isFiller(WishText.fold(unread))),
        // "mindre gluten" and "räkor blä" are no word searches to be widened.
        fixed: unsure != null,
      );
    }
    final wish = TypedWish.read(text, lexicon);
    return _Reading(
      [...said, ...SearchTerms.read(wish.words.join(' '))],
      wish: wish,
      asTitle: asTitle,
      unclear: beside ?? wish.unclear,
      asks: beside != null,
    );
  }

  /// "inte allt för krångligt" is "inte krångligt".
  static final _notVery = RegExp(
    '(?<![a-zåäö])(inte|ej)(?: (?:allt|alltför|för|så|speciellt|särskilt|'
    'jätte|väldigt|hur))+ (?=[a-zåäö])(?!mycket|många|lång)',
    caseSensitive: false,
  );

  /// "julbord-mappen" and "julbordsboken" are the cookbook Julbord.
  static Set<String> _namesIn(String title) => {
    title,
    title.replaceFirst(_ofBook, ''),
    title.replaceFirst(RegExp('s?${_ofBook.pattern}'), ''),
  };
  static final _ofBook = RegExp(
    r'[ -]?(?:mappen|boken|kokboken|samlingen|listan|recept|recepten)$',
  );

  /// "aldrig lagat" says something about the person, not a no to a food, so
  /// it is taken out before a no is looked for.
  static (String, List<SearchTerm>) _history(String query) {
    var text = ' ${WishText.tokens(query).join(' ')} ';
    final said = <SearchTerm>[];
    for (final (phrase, meaning) in SearchTerms.saidWithNo) {
      // "inte gjort med nötter" is about the nuts.
      if (!text.contains(' $phrase ') || text.contains(' $phrase med ')) {
        continue;
      }
      said.add(SearchTerm(phrase, meaning: meaning));
      text = text.replaceFirst(' $phrase ', ' ');
    }
    return said.isEmpty ? (query, said) : (text.trim(), said);
  }

  /// Nothing meets all of [reading]: corrects slips and parts long words,
  /// leaves out words no recipe has, and then shows the recipes that have the
  /// most of what only describes the dish. A no, a diet and an allergen stay
  /// as they were asked.
  static ({List<Recipe> found, SearchNote note})? _nearest(
    List<Recipe> recipes,
    _Reading reading,
  ) {
    if (reading.fixed || _namesAllergenBesideDemand(reading)) return null;
    final corrected = <String>[];
    final skipped = <String>[];
    final lexicon = CodeLexiconProvider.lexicon;

    bool isDead(SearchTerm term) =>
        !recipes.any((r) => RecipeText.meets(r, term));
    // Lazily, since most searches find something.
    late final known = {
      for (final recipe in recipes) ...RecipeText.of(recipe).foodWords,
      ...SearchTerms.knownWords,
    };
    final terms = <SearchTerm>[];
    for (final term in reading.terms!) {
      if (!term.isPlainWord ||
          term.words.isEmpty ||
          isAllergyWord(term.said, lexicon) ||
          !isDead(term)) {
        terms.add(term);
        continue;
      }
      final demand = WordForms.demandMeant(
        term.said,
        SearchTerms.demandWords,
      );
      if (demand != null) {
        corrected.add(demand);
        terms.addAll(SearchTerms.read(demand));
        continue;
      }
      final parts = SearchTerms.parts(
        term.said,
        known,
      ).where((way) => way.every((t) => !isDead(t))).firstOrNull;
      if (parts != null) {
        terms.addAll(parts);
        continue;
      }
      final meant = [
        for (final word in WordForms.corrections(
          term.said,
          known,
          inSentence: reading.terms!.length > 3,
        ))
          ...SearchTerms.read(word),
      ].where((t) => !isDead(t)).toList();
      if (meant.isEmpty) {
        skipped.add(term.said);
        continue;
      }
      corrected.addAll(meant.map((t) => t.said));
      terms.add(
        SearchTerm(
          term.said,
          either: [
            for (final t in meant) [t],
          ],
        ),
      );
    }
    if (terms.isEmpty) return null;
    ({List<Recipe> found, SearchNote note}) answer(List<Recipe> found) => (
      found: found,
      note: SearchNote(corrected: corrected, skipped: skipped),
    );
    final found = recipes.where(reading.withTerms(terms).test).toList();
    if (found.isNotEmpty) return answer(found);

    // First only what describes the dish yields, then the foods too.
    for (final isLoose in [_isDescription, _isWish]) {
      final loose = terms.where(isLoose).toList();
      if (loose.isEmpty || loose.length == 1 && terms.length == 1) continue;
      final near = _mostOf(
        recipes,
        reading.withTerms([
          for (final term in terms)
            if (!loose.contains(term)) term,
        ]),
        loose,
      );
      if (near.isEmpty) continue;
      skipped.addAll([
        for (final term in loose)
          if (!near.every((r) => RecipeText.meets(r, term))) term.said,
      ]);
      return answer(near);
    }
    return null;
  }

  static bool _isDescription(SearchTerm term) =>
      term.isDescriptive ||
      (term.either.isNotEmpty &&
          term.either.every((way) => way.every((t) => t.isDescriptive)));

  /// All but a diet, an allergen and what is said of an allergy.
  static bool _isWish(SearchTerm term) =>
      !term.isDemand &&
      term.either.every((way) => way.every(_isWish)) &&
      !isAllergyWord(term.said, CodeLexiconProvider.lexicon);

  /// The recipes that meet [firm] and the most of [loose].
  static List<Recipe> _mostOf(
    List<Recipe> recipes,
    _Reading firm,
    List<SearchTerm> loose,
  ) {
    // Something asked for must be left: "glutenfri fika" is not every dish
    // without gluten.
    var most = firm.terms!.any((t) => !t.isDemand) ? 0 : 1;
    var near = <Recipe>[];
    for (final recipe in recipes) {
      final met = loose
          .where((t) => RecipeText.meets(recipe, t))
          // "Helgfrukost" is a breakfast before it is for the weekend, and
          // what the dish is called says more than a row in it.
          .fold(
            0,
            (sum, t) =>
                sum +
                (t.isMeal || RecipeText.of(recipe).isInName(t.said) ? 3 : 1),
          );
      if (met < most || !firm.test(recipe)) continue;
      if (met > most) near = [];
      most = met;
      near.add(recipe);
    }
    return near;
  }

  /// "räkfritt" names no allergen the app knows. The box still looks for the
  /// word, as in "sockerfri", so this is only shown when nothing is found.
  static String? _unknownFreeFrom(String query, Lexicon lexicon) =>
      WishText.tokens(WishText.prepare(query))
          .where(
            (word) =>
                looksLikeAllergyWord(word) &&
                allergenFreeKey(word, lexicon) == null,
          )
          .firstOrNull;

  static List<String> queryWords(String query) => fold(
    query,
  ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// Search-only folding. [SwedishCharacterNormalizer] is a contract shared
  /// with the server and must not change, so the extra accents live here.
  static String fold(String input) {
    final swedish = SwedishCharacterNormalizer.normalize(input);
    if (swedish.codeUnits.every((unit) => unit < 128)) return swedish;
    final buffer = StringBuffer();
    for (final rune in swedish.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_accentFolds[char] ?? char);
    }
    return buffer.toString();
  }

  static const Map<String, String> _accentFolds = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'æ': 'ae',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ø': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
    'ß': 'ss',
  };

  /// The auto tags the recipe page shows, after the person's own edits, both
  /// as the stored word ("pasta-dish") and as shown ("Pasta").
  static Iterable<String> autoTagText(
    Recipe recipe, {
    required bool freeFrom,
  }) sync* {
    for (final tag in effectiveTags(recipe)) {
      yield tag;
      yield TagDisplayUtils.getDisplayName(tag);
    }

    for (final diet in DietaryConfig.userVisible) {
      // The shared verdict: a stale FREE, a missing baked-in part (BUT-2519)
      // and the user's own correction count here as on the recipe page.
      final verdict = AllergenVerdict.forDietary(recipe, diet.key);
      if (verdict.effective == TriState.free) yield diet.tagSv;
    }
    // "fiskfri" must not be found by "fisk".
    if (!freeFrom) return;
    for (final allergen in AllergenConfig.all) {
      final freeTag = allergen.freeTag;
      if (freeTag == null) continue;
      final verdict = AllergenVerdict.forAllergen(recipe, allergen.key);
      if (verdict.effective == TriState.free) yield freeTag;
    }
  }

  static Set<String> effectiveTags(Recipe recipe) {
    final tags = {...?recipe.tagResult?.tags};
    return recipe.tagOverrides?.getEffectiveTags(tags) ?? tags;
  }

  static bool matchesNumber(Recipe recipe, String word) {
    if (double.tryParse(word) == null) return false;
    return [
      recipe.portions,
      recipe.timeMinutes,
      recipe.rating,
    ].any((value) => value != null && value.toString().contains(word));
  }
}

class _Reading {
  _Reading(
    this.terms, {
    this.wish,
    this.asTitle = '',
    this.unclear,
    this.fixed = false,
    this.asks = false,
  });

  /// Null when nothing was typed.
  final List<SearchTerm>? terms;
  final TypedWish? wish;
  final String asTitle;
  final String? unclear;

  /// Whether the terms must stand as they are.
  final bool fixed;

  /// Whether [unclear] may be a food to keep out, so nothing is shown.
  final bool asks;

  /// Whether no food, diet or allergen is refused or asked to be kept out.
  bool get isPlain =>
      wish == null &&
      unclear == null &&
      !fixed &&
      !terms!.any((term) => term.isDemand);

  _Reading withTerms(List<SearchTerm> terms) => _Reading(
    terms,
    wish: wish,
    asTitle: asTitle,
    unclear: unclear,
    asks: asks,
  );

  bool test(Recipe recipe) {
    if (asks) return false;
    if ((wish?.allows(recipe) ?? true) &&
        terms!.every((term) => RecipeText.meets(recipe, term))) {
      return true;
    }
    // "Kaka utan ägg" is found by its own name although the app does not
    // know, but not when the app knows that there is egg in it.
    return RecipeText.of(recipe).isCalled(asTitle) &&
        !(wish?.isBrokenBy(recipe) ?? false) &&
        !terms!.any((t) => t.isDemand && !RecipeText.meets(recipe, t));
  }
}
