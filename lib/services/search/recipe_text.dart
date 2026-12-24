import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/search_meaning.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/search/word_forms.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// What one recipe says, folded for searching. Kept as long as the recipe
/// object is, since every keystroke asks the whole library. Only what the
/// recipe itself holds is kept: a verdict or a correction can change beside it.
class RecipeText {
  RecipeText._(Recipe recipe)
    : _name = [
        recipe.title,
        ?recipe.sourceAuthor,
        for (final tag in recipe.core.personalTags ?? const [])
          tag.name as String,
      ].map((text) => RecipeSearchMatcher.fold(text)).join(' | '),
      _food = _tokens([recipe.title, ...recipe.ingredients]),
      _about = [
        recipe.description,
        recipe.mealType,
        ?recipe.cuisine,
      ].map((text) => RecipeSearchMatcher.fold(text)).join(' | '),
      _rest = [
        ...recipe.ingredients,
        ...recipe.instructions,
      ].map((text) => RecipeSearchMatcher.fold(text)).join(' | '),
      _names = {
        ?recipe.sourceAuthor,
        for (final tag in recipe.core.personalTags ?? const [])
          tag.name as String,
      }.map(RecipeSearchMatcher.fold).toSet();

  static final _kept = Expando<RecipeText>();
  static RecipeText of(Recipe recipe) => _kept[recipe] ??= RecipeText._(recipe);

  /// The cookbooks it is in and who it is by.
  final Set<String> _names;
  final String _name;
  final Set<String> _food;

  /// What the recipe says about itself: the description, meal and kitchen.
  final String _about;
  final String _rest;

  static Set<String> _tokens(Iterable<String> texts) => {
    for (final text in texts)
      ...WishText.tokens(text).map(WishText.fold).where((w) => w.length > 2),
  };

  /// The words of the title and the ingredients.
  Set<String> get foodWords => _food;

  /// Whether the recipe is about [word], rather than having it in a step.
  bool isAbout(String word) =>
      _name.contains(word) ||
      _about.contains(word) ||
      _food.any((token) => WordForms.isForm(token, word));

  bool isInName(String word) => _name.contains(word);

  bool isCalled(String words) => _name.contains(words);

  /// Whether [words] stand whole in the name: "räkor ut" is not in "Räkor
  /// utan skal".
  bool isTitled(String words) =>
      RegExp(SwedishWordBoundary.bounded(RegExp.escape(words))).hasMatch(_name);

  static bool meets(Recipe recipe, SearchTerm term) {
    final text = of(recipe);
    if (term.freeFrom case final allergen?) {
      final verdict = AllergenVerdict.forAllergen(recipe, allergen).effective;
      return verdict == TriState.free ||
          (verdict != TriState.contains && text.isCalled(term.said));
    }
    if (term.portions case final portions?) return recipe.portions == portions;
    if (term.either.any((all) => all.every((t) => meets(recipe, t)))) {
      return true;
    }
    final meaning = term.meaning;
    if (meaning?.diet case final diet?) {
      final verdict = AllergenVerdict.forDietary(recipe, diet).effective;
      return verdict == TriState.free ||
          (verdict != TriState.contains && text.isCalled(term.said));
    }
    return term.words.any((word) => text._says(recipe, word, term)) ||
        (meaning != null && text._has(recipe, meaning));
  }

  bool _says(Recipe recipe, String word, SearchTerm term) {
    if (word.length < 4 ? _hasShort(_name, word) : _name.contains(word)) {
      return true;
    }
    if (word.length < 4
        ? _hasShort(_about, word, whole: true)
        : _about.contains(word)) {
      return true;
    }
    if (term.isDescriptive) return false;
    if (word.length > 2 &&
        _food.any((token) => WordForms.isForm(token, word))) {
      return true;
    }
    // A word the vocabulary knows as a food or a dish has its own ways to be
    // found; in the steps it is as often a tool ("baka i en gryta").
    if (term.meaning == null &&
        (word.length < 4
            ? _hasShort(_rest, word, whole: true)
            : _rest.contains(word))) {
      return true;
    }
    return RecipeSearchMatcher.autoTagText(
              recipe,
              freeFrom: word.contains('fri'),
            )
            .map(RecipeSearchMatcher.fold)
            .any(
              (tag) =>
                  word.length < 4 ? _hasShort(tag, word) : tag.contains(word),
            ) ||
        RecipeSearchMatcher.matchesNumber(recipe, word);
  }

  /// A few letters are looked for where a word starts or ends, since they are
  /// inside too many: "ris" is not in "grissini". In the steps they must be
  /// the [whole] word, or "ägg" would be in "lägg".
  static bool _hasShort(String text, String word, {bool whole = false}) {
    var at = text.indexOf(word);
    while (at >= 0) {
      final end = at + word.length;
      final starts = at == 0 || !_letter(text.codeUnitAt(at - 1));
      final ends = end == text.length || !_letter(text.codeUnitAt(end));
      if (whole ? starts && ends : starts || (word.length > 2 && ends)) {
        return true;
      }
      at = text.indexOf(word, at + 1);
    }
    return false;
  }

  static bool _letter(int c) =>
      (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39);

  bool isNamed(String name) => _names.contains(name);

  static final _foods = Expando<List<String>>();

  bool _has(Recipe recipe, SearchMeaning meaning) {
    final minutes = recipe.timeMinutes;
    if (meaning.maxMinutes case final most?) {
      if (minutes != null && minutes > 0) return minutes <= most;
      final tags = RecipeSearchMatcher.effectiveTags(recipe);
      return tags.any((tag) => (_timeTags[tag] ?? 999) <= most) ||
          (most >= 30 && tags.any(meaning.tags.contains));
    }
    if (meaning.minMinutes case final least?) {
      if (minutes != null && minutes >= least) return true;
    }
    if (meaning.maxIngredients case final most?) {
      final rows = recipe.ingredients.length;
      if (rows > 0 && rows <= most) return true;
    }
    if (meaning.minRating case final least?) {
      if ((recipe.rating ?? 0) >= least) return true;
    }
    if (meaning.not.isNotEmpty &&
        RecipeSearchMatcher.effectiveTags(recipe).any(meaning.not.contains)) {
      return false;
    }
    final portions = recipe.portions ?? 0;
    if (meaning.minPortions case final least?) {
      if (portions >= least) return true;
    }
    if (meaning.maxPortions case final most?) {
      if (portions > 0 && portions <= most) return true;
    }
    if (meaning.minCooked case final least?) {
      if (recipe.cookCount >= least) return true;
    }
    if (meaning.favorite && recipe.isFavorite) return true;
    if (meaning.safeCard) {
      return DishFamiliarities.of(recipe) == DishFamiliarity.safe;
    }
    if (meaning.uncooked) {
      return DishFamiliarities.of(recipe) == DishFamiliarity.fresh;
    }
    if (meaning.meals.contains(recipe.mealType)) return true;
    if (meaning.tags.isNotEmpty &&
        RecipeSearchMatcher.effectiveTags(recipe).any(meaning.tags.contains)) {
      return true;
    }
    if (meaning.foods.isEmpty) return false;
    final foods = _foods[meaning] ??= [
      for (final food in meaning.foods.split(' '))
        RecipeSearchMatcher.fold(food),
    ];
    return foods.any(
      (food) => _food.any(
        (token) => food.length < 4
            ? token == food || (token.length > 5 && token.endsWith(food))
            : WordForms.isForm(token, food),
      ),
    );
  }

  static const _timeTags = {
    'under-15-min': 15,
    'under-30-min': 30,
    'under-45-min': 45,
    'under-60-min': 60,
  };
}
