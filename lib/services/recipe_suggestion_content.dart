import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/allergen_diet_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/recipe_suggestion_lines.dart';
import 'package:butlery/services/tagging/tag_display_utils.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

/// What of a recipe a suggestion carries, changes and shows. Reads and writes
/// nothing; RecipeSuggestionService does that.
abstract final class RecipeSuggestionContent {
  static Map<String, Object?> _text(Recipe r) => {
    'title': r.title,
    'description': r.description,
    // One field to the reader: a recipe has a portion count or a yield.
    'portions': r.portions ?? r.yieldText,
    'timeMinutes': r.timeMinutes,
    'mealType': r.mealType,
  };

  /// Only what a suggestion can change: the suggester's own tags, heart and
  /// cook marks lie over the copy they read, and are not the owner's to see.
  static Recipe forOwner(Recipe edited) {
    final core = edited.core;
    return Recipe(
      core: RecipeCore(
        id: core.id,
        title: core.title,
        description: core.description,
        ingredients: core.ingredients,
        structuredIngredients: core.structuredIngredients,
        instructions: core.instructions,
        instructionSections: core.instructionSections,
        portions: core.portions,
        yieldText: core.yieldText,
        timeMinutes: core.timeMinutes,
        mealType: core.mealType,
        imageUrls: core.imageUrls,
        sourceUrl: core.sourceUrl,
        createdBy: core.createdBy,
        createdAt: core.createdAt,
        updatedAt: core.updatedAt,
      ),
      type: RecipeType.personal,
    );
  }

  /// [own] with what [changes] lists taken from [s], and everything else as the
  /// owner has it. Without a list the whole text is taken.
  static Recipe taken(
    Recipe own,
    Recipe s,
    RecipeSuggestionChanges? changes,
  ) {
    bool takes(String field) => changes?.fields.contains(field) ?? true;
    var taken = own.copyWith(
      title: takes('title') ? s.title : own.title,
      description: takes('description') ? s.description : own.description,
      portions: takes('portions') ? s.portions : own.portions,
      yieldText: takes('portions') ? s.yieldText : own.yieldText,
      timeMinutes: takes('timeMinutes') ? s.timeMinutes : own.timeMinutes,
      mealType: takes('mealType') ? s.mealType : own.mealType,
    );
    if (takes('ingredients')) {
      taken = taken.copyWith(
        ingredients: s.ingredients,
        // The structured list must line up with the new ingredient lines, or
        // Recipe.structuredIngredients falls back to raw lines and the owner
        // loses section headings and parsed amounts (portion scaling,
        // shopping aggregation). Rebuilt from the final lines the way the
        // owner's own editor does (RecipeFormState.createRecipe, BUT-1232):
        // a line the owner has keeps their entry, and a new one is read from
        // the line itself. The suggester's amount and name are not taken,
        // since the owner is shown the line only; their headings are.
        structuredIngredients: s.ingredients.isEmpty
            ? null
            : StructuredIngredientDeriver.deriveAll(
                s.ingredients,
                reuse: own.core.structuredIngredients,
                sections: _sectionsOf(s),
              ),
        // Cleared so the recipe repository normalises the new lines on
        // write (IngredientProcessor.needsNormalization).
        ingredientsNormalized: null,
      );
    }
    if (takes('instructions')) {
      taken = taken.copyWith(
        instructions: s.instructions,
        // The step headings belong to the new steps; the owner's would sit
        // on whichever steps now have their positions (BUT-2518).
        instructionSections: s.core.instructionSections,
      );
    }
    if (changes == null) return taken;
    if (takes(RecipeSuggestionChanges.source) &&
        RecipeSuggestionChanges.isUsableSource(s.sourceUrl)) {
      final source = s.sourceUrl.orEmpty().trim();
      if (source != own.sourceUrl.orEmpty().trim()) {
        taken = taken.copyWith(
          sourceUrl: source.isEmpty ? null : source,
          // The author belongs to the old page.
          sourceAuthor: null,
        );
      }
    }
    return _withTags(taken, changes);
  }

  /// [recipe] with the tag changes that [tagsOf] shows. One that would not
  /// show, such as removing a tag the recipe lacks, would otherwise be stored
  /// and act later without the owner having seen it.
  static Recipe _withTags(Recipe recipe, RecipeSuggestionChanges changes) {
    final editedBy = recipe.ownerUid.orEmpty();
    TagOverrides overridesOf(Recipe r) =>
        r.tagOverrides ?? const TagOverrides();
    Recipe adding(Iterable<String> tags, Recipe to) => tags.isEmpty
        ? to
        : to.copyWith(
            tagOverrides: tags.fold<TagOverrides>(
              overridesOf(to),
              (o, tag) => o.withTagAdded(tag, editedBy: editedBy),
            ),
          );

    final had = RecipeSuggestionChanges.effectiveTags(recipe);
    var tagged = recipe;
    for (final tag in changes.tagsRemoved) {
      if (!tagsOf(tagged).contains(tag)) continue;
      tagged = tagged.copyWith(
        tagOverrides: overridesOf(
          tagged,
        ).withTagRemoved(tag, editedBy: editedBy),
      );
    }
    final added = changes.tagsAdded.where((t) => !had.contains(t)).toList();
    final shown = tagsOf(adding(added, tagged)).toSet();
    return adding(added.where(shown.contains), tagged);
  }

  /// The heading of each ingredient line, or null when [recipe] has none that
  /// line up with its lines.
  static List<String?>? _sectionsOf(Recipe recipe) {
    final stored = recipe.core.structuredIngredients;
    final aligned = recipe.structuredIngredients;
    return identical(stored, aligned)
        ? [for (final entry in aligned) entry.section]
        : null;
  }

  /// What taking [changes] from [suggested] does to [current], [photo] being the
  /// suggested picture.
  static ConflictDiff diff(
    Recipe current,
    Recipe suggested,
    RecipeSuggestionChanges changes, {
    String? photo,
  }) {
    final after = taken(current, suggested, changes);
    final tags = tagsOf(current);
    final tagsAfter = tagsOf(after);
    return _compare(
      current,
      after,
      {
        RecipeSuggestionChanges.source: after.sourceUrl.orEmpty(),
        RecipeSuggestionChanges.photo:
            photo ?? current.imageUrls.firstOrNull.orEmpty(),
        // The tags the recipe has keep their places, so a new one reads as
        // added at the end.
        tagsField: _names([
          ...tags.where(tagsAfter.contains),
          ...tagsAfter.where((t) => !tags.contains(t)),
        ]),
      },
      {
        RecipeSuggestionChanges.source: current.sourceUrl.orEmpty(),
        RecipeSuggestionChanges.photo: current.imageUrls.firstOrNull.orEmpty(),
        tagsField: _names(tags),
      },
    );
  }

  /// What replacing the text of [current] with that of [after] does, for a
  /// suggestion without a list of changes.
  static ConflictDiff textDiff(Recipe current, Recipe after) =>
      _compare(current, after, const {}, const {});

  static ConflictDiff _compare(
    Recipe current,
    Recipe after,
    Map<String, Object?> alsoAfter,
    Map<String, Object?> alsoNow,
  ) => ConflictDiff(
    [
      ...ConflictDiff.fromMaps(
        {..._text(after), ...alsoAfter},
        {..._text(current), ...alsoNow},
      ).changedFields,
      ...SuggestionLinesDiff.between(current, after),
    ]..sort((a, b) => a.fieldKey.compareTo(b.fieldKey)),
  );

  /// The key a tag change has in the comparison.
  static const tagsField = 'tags';

  static String _names(List<String> tags) =>
      TagDisplayUtils.getDisplayNames(tags).join(', ');

  /// The tags of [recipe] an invited person may see and suggest changes to, in
  /// the order a recipe shows them.
  static List<String> tagsOf(Recipe recipe) {
    final tags = RecipeSuggestionChanges.effectiveTags(
      recipe,
    ).where((t) => !isAllergenOrDietTag(t)).toSet();
    return TagDisplayUtils.getTopTags(
      tags,
      recipe.tagOverrides?.addedTags ?? const {},
      limit: tags.length,
    );
  }
}
