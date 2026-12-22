/// Cleans the user-supplied text on a [Recipe] before it is written anywhere.
///
/// It sits beside `html_sanitizer.dart` rather than in `lib/core/utils/` because
/// it imports both a model and a service, which no file in `core/utils` does
/// BOTH of today (three import one or the other); the repository already
/// imports from this directory. (An earlier draft said "2 of 30", which a
/// reviewer counted and disproved. The placement was right, the evidence for it
/// was invented.)
///
/// ## What it does and does not do
///
/// `sanitizeText` strips null bytes and control characters and folds Cyrillic
/// homoglyphs to Latin. **It does not remove HTML** — that is not this
/// function's job and nothing downstream relies on it doing so.
///
/// `sanitizeUrl` is the part that matters: it blanks a value whose scheme is
/// `javascript:`, `data:` or `vbscript:`. The render guard in
/// `lib/core/utils/external_link.dart` is the user-facing protection rather than
/// this function alone.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';

/// [recipe] with `title`, `description` and `sourceUrl` cleaned.
///
/// `ingredients` is passed through untouched, so a caller may test an
/// ingredient-derived predicate on the result and get the same answer it would
/// have got on the input.
///
/// **`updatedAt` is passed through explicitly, and that line is load-bearing.**
/// `Recipe.copyWith` defaults it to `clock.now()`, so cleaning a recipe would
/// otherwise restamp it, and a sanitize is not an edit. Two concrete costs:
/// `watchRecipes` and `loadMoreRecipes` both order on `core.updatedAt`, so a
/// restamp jumps the recipe to the top of the user's list for no reason the
/// user can see; and the object handed back to the caller would disagree with
/// the edit that produced it.
///
/// There is NO last-write-wins reconciliation behind this — an earlier version
/// of this comment invented one. The offline sync writes with `merge: true` and
/// no timestamp comparison anywhere, so the offline copy wins regardless.
/// Sort order and caller honesty are the real reasons.
///
/// **A behaviour change this introduced, named rather than left to be found:**
/// the private sanitizer this replaced used a bare `copyWith`, so `update()`
/// restamped on every call. It no longer does. The rule, rather than a roster
/// that goes stale: any caller that REUSES the stored `recipe.core` — every
/// membership operation in `RecipeMemberManager` — now leaves `updatedAt` alone, so those no longer re-sort the recipe. A
/// caller that goes through `copyWith` still restamps, which is what
/// `SocialRecipeMembershipService` does. That is the
/// better behaviour (a share is not an edit either), but it is a change.
/// It holds only where `ingredientsNormalized` is already CURRENT: `update`
/// runs its own `copyWith(ingredientsNormalized:)` whenever
/// `IngredientProcessor.needsNormalization` is true — which is
/// `getNormalizationIfNeeded(recipe) != null` — and THAT one restamps. That
/// fires on a null field, on a length mismatch and on a content mismatch — so
/// it covers recipes created offline (nothing on the offline path normalizes)
/// and any recipe whose ingredients were edited offline.
///
/// `dataChecksum` IS recomputed (passing `title` makes `copyWith` recompute it),
/// and that is correct — the checksum must describe the text actually stored.
/// The same recompute flips `dataIntegrityStatus` to `valid` in memory; the
/// field is derived on read and never serialized, so the effect stops at the
/// returned object.
Recipe sanitizeRecipeText(Recipe recipe) {
  final sanitizer = HtmlSanitizer.instance;
  return recipe.copyWith(
    title: sanitizer.sanitizeText(recipe.title),
    description: sanitizer.sanitizeText(recipe.description),
    sourceUrl: recipe.core.sourceUrl != null
        ? sanitizer.sanitizeUrl(recipe.core.sourceUrl!)
        : null,
    updatedAt: recipe.updatedAt,
  );
}

/// The denormalized recipe text a `shared_content` row carries, cleaned.
///
/// BUT-1819.
({String title, String description}) sanitizeSharedRecipeText(
  String title,
  String description,
) {
  final sanitizer = HtmlSanitizer.instance;
  return (
    title: sanitizer.sanitizeText(title),
    description: sanitizer.sanitizeText(description),
  );
}
