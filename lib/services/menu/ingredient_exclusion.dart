import 'package:butlery/models/menu/dislike_vocabulary.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';

/// Decides whether a recipe contains an ingredient the prompt excluded with
/// "utan X", by the same token rule as a disliked ingredient, so "utan lök"
/// and "ogillar lök" give one answer. A substring test made "utan lök" drop
/// every vitlök recipe and missed inflected forms.
class IngredientExclusion {
  const IngredientExclusion._();

  /// A word the dislike vocabulary knows is matched by its table
  /// ([DislikeVocabulary.recipeContainsAny]). Any other word is free text
  /// from the prompt and has no table entry, so a token hits when it starts
  /// with the word, as a dislike prefix does. That over-excludes ("ost" also
  /// drops ostron), which is the safe direction for an explicit "utan".
  static bool recipeContainsWord(Recipe recipe, String word) {
    final w = word.toLowerCase();
    if (DislikeVocabulary.keys.contains(w)) {
      return DislikeVocabulary.recipeContainsAny(recipe, {w});
    }
    for (final line in recipe.ingredients) {
      for (final token in _tokens(line)) {
        if (token.startsWith(w)) return true;
      }
    }
    // "Löken", "laxen", and "korv" in "falukorv". Only for a food: "maten"
    // without its ending starts "matolja".
    final folded = WishText.fold(w);
    return RefusalWords.isNamed(folded) &&
        DeniedFood.isIn(recipe, folded, inTitle: false);
  }

  /// Whether [recipe] holds [word] by its tags, its ingredients or its title.
  /// Wider than [recipeContainsWord], for a food someone took away from a week:
  /// a dish may be called "Laxpasta" and list no salmon.
  static bool holds(Recipe recipe, String word) =>
      (recipe.tagResult?.tags.contains(word) ?? false) ||
      recipeContainsWord(recipe, word) ||
      DeniedFood.isIn(recipe, WishText.fold(word));

  // Same letter set as DislikeVocabulary, so a token means one thing in both.
  static final RegExp _nonLetter = RegExp(r'[^a-zåäöéèüñ]+');

  static List<String> _tokens(String line) =>
      line.toLowerCase().split(_nonLetter).where((t) => t.isNotEmpty).toList();
}
