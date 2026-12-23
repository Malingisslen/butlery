import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/cache/content_fingerprint.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// Looks up the recipe the user already has that an import duplicates.
abstract final class DuplicateRecipeFinder {
  // Minimum Jaccard similarity to flag as potential duplicate
  static const _contentThreshold = 0.6;

  // URL/title matches are at least this similar by definition
  static const _exactMatchMinScore = 0.8;

  static const _lookupTimeout = Duration(seconds: 5);

  static bool meetsContentThreshold(double score) => score >= _contentThreshold;

  /// URL / title matches are confirmed without the content score, so the sheet
  /// never shows an unrealistically low percentage for one.
  static double clampToExactMatchFloor(double score) =>
      score < _exactMatchMinScore ? _exactMatchMinScore : score;

  /// A pasted or archived recipe carries a source label rather than an
  /// address, and every recipe from that source shares it, so matching on it
  /// would offer any earlier one as the duplicate.
  static bool isDedupableSourceUrl(String? sourceUrl) =>
      isSafeExternalUrl(sourceUrl);

  /// The duplicate of [recipe] and how alike they are, or null. A lookup that
  /// fails is logged and lets the import go on.
  ///
  /// [bySource] false leaves the address out: recipes read off one page share
  /// it without being the same recipe.
  ///
  /// [localOnly] compares with the recipes already in memory and reads nothing,
  /// for a file that can hold hundreds.
  static Future<({Recipe existing, double score})?> find(
    UnifiedRecipeService recipeService,
    Recipe recipe, {
    bool bySource = true,
    bool localOnly = false,
  }) async {
    try {
      final fingerprinter = ContentFingerprint();
      double similarity(Recipe other) => fingerprinter.recipeSimilarity(
        titleA: recipe.title,
        ingredientsA: recipe.ingredients,
        titleB: other.title,
        ingredientsB: other.ingredients,
      );

      // Source URL first (most reliable), then title.
      final sourceUrl = recipe.sourceUrl;
      List<Recipe> matches = [];
      if (bySource && isDedupableSourceUrl(sourceUrl)) {
        matches = localOnly
            ? [
                for (final r in recipeService.recipes)
                  if (r.sourceUrl == sourceUrl) r,
              ]
            : await recipeService
                  .findBySourceUrl(sourceUrl!)
                  .timeout(_lookupTimeout, onTimeout: () => const []);
      }
      if (matches.isEmpty && recipe.title.isNotEmpty) {
        final title = recipe.title.trim().toLowerCase();
        matches = localOnly
            ? [
                for (final r in recipeService.recipes)
                  if (r.title.trim().toLowerCase() == title) r,
              ]
            : await recipeService
                  .findByTitle(recipe.title)
                  .timeout(_lookupTimeout, onTimeout: () => const []);
      }
      if (matches.isNotEmpty) {
        final existing = matches.first;
        return (
          existing: existing,
          score: existing.ingredients.isEmpty
              ? 1.0
              : clampToExactMatchFloor(similarity(existing)),
        );
      }
      if (recipe.ingredients.isEmpty) return null;

      Recipe? best;
      var bestScore = 0.0;
      for (final existing in recipeService.recipes) {
        if (existing.ingredients.isEmpty) continue;
        final score = similarity(existing);
        if (score > bestScore) {
          bestScore = score;
          best = existing;
        }
      }
      if (best == null || !meetsContentThreshold(bestScore)) return null;
      return (existing: best, score: bestScore);
    } catch (e) {
      AppLogger.warning('Duplicate check failed: ${e.runtimeType}');
      return null;
    }
  }
}
