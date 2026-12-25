// lib/widgets/recipe/recipe_about_sheet.dart
//
// The "Om receptet" sheet: the full allergen and diet assessment, the
// description, the tags and the person's own tags. Both the "Om receptet" row
// and the allergen tags at the head of the recipe page open it (Malin
// 2026-12-20).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/services/tagging/status_basis.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart'
    show recipeAllergenStatusOf;
import 'package:butlery/widgets/recipe/recipe_personal_tags_row.dart';
import 'package:butlery/widgets/recipe/recipe_tags_row.dart';
import 'package:butlery/widgets/recipe/recipe_unknown_foods.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart'
    show ConfirmAllergen;
import 'package:butlery/widgets/tagging/tag_result_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';

/// The body of the sheet, under its "Om receptet" head.
///
/// The assessment comes first so that "Ej kontrollerat", the degraded
/// tagger, outdated tags and unverified ingredient data are read before a
/// long description can push them below the fold.
///
/// The disclaimer: the sheet always carries it under the assessment, from
/// whichever row it was opened, because the sheet covers the page.
class RecipeAboutSheet extends StatelessWidget {
  const RecipeAboutSheet({
    required this.recipe,
    required this.prefs,
    this.onResetAllergenOverride,
    this.onConfirmAllergen,
    this.isTaggingDegraded = false,
    this.choices,
    this.canAnswerFoods = false,
    this.onManageTags,
    super.key,
  });

  final Recipe recipe;
  final UserAllergenPreferences prefs;

  /// Removes the user's override for one allergen. Null hides the button.
  final ValueChanged<String>? onResetAllergenOverride;

  /// Stores the user's yes to someone else's "free from", or takes it back.
  /// Null hides the buttons.
  final ConfirmAllergen? onConfirmAllergen;

  final bool isTaggingDegraded;

  /// What the page reads as "Blir … om du väljer …" (BUT-2483); null shows
  /// every key by its status.
  final RecipeChoiceReading? choices;

  /// Whether the reader may say what an unknown ingredient is here. False on
  /// a recipe they have only been shown.
  final bool canAnswerFoods;

  /// Opens "Hantera taggar" over the sheet; null hides the button.
  final void Function(BuildContext context)? onManageTags;

  /// Whether the sheet would hold anything: with allergens hidden on recipe
  /// pages it has only the description and the tags.
  static bool hasContent(
    Recipe recipe,
    UserAllergenPreferences prefs, {
    bool canManageTags = false,
  }) =>
      prefs.showOnDetail ||
      canManageTags ||
      recipe.description.isNotEmpty ||
      RecipeTagsRow.topTags(recipe).isNotEmpty ||
      (recipe.personalTagIds?.isNotEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasDescription = recipe.description.isNotEmpty;
    final hasTags = RecipeTagsRow.topTags(recipe).isNotEmpty;
    final hasPersonalTags = recipe.personalTagIds?.isNotEmpty ?? false;
    final manage = onManageTags;
    final blocks = <Widget>[
      if (prefs.showOnDetail) _assessment(context),
      if (hasDescription)
        Text(
          recipe.description,
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant),
        ),
      if (hasTags || manage != null)
        RecipeTagsRow(
          recipe: recipe,
          onManageTags: manage == null ? null : () => manage(context),
        ),
      if (hasPersonalTags)
        RecipePersonalTagsRow(tagIds: recipe.personalTagIds!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: AppDimensions.space16),
          blocks[i],
        ],
      ],
    );
  }

  Widget _assessment(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tagResult = recipe.tagResult;
    StatusBasis? basisOf(ChoiceKeyKind kind, String key) =>
        StatusBasis.of(recipe, kind, key);
    TriState dietOf(String key) =>
        AllergenVerdict.forDietary(recipe, key).effective;
    if (tagResult == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isTaggingDegraded) ...[
            InlineWarning(
              icon: ButleryIcons.triangleAlert,
              color: cs.error,
              text: context.l10n.taggingDegradedWarning,
            ),
            const SizedBox(height: AppDimensions.space8),
          ],
          StatusRows(
            tagResult: null,
            trackedAllergens: prefs.trackedAllergens,
            trackedDiets: prefs.trackedDietary,
            allergenStatusOf: recipeAllergenStatusOf(recipe),
            dietaryStatusOf: dietOf,
            overrides: recipe.tagOverrides,
            basisOf: basisOf,
          ),
          const SizedBox(height: AppDimensions.space12),
          const Padding(
            padding: EdgeInsets.only(top: AppDimensions.space4),
            child: AllergenDisclaimer(),
          ),
        ],
      );
    }
    return TagResultDisplay(
      tagResult: _asRead(MissingPartGuard.capResult(recipe, tagResult)),
      userAllergenPrefs: prefs.trackedAllergens,
      userDietaryPrefs: prefs.trackedDietary,
      allergenStatusOf: recipeAllergenStatusOf(recipe),
      dietaryStatusOf: dietOf,
      overrides: recipe.tagOverrides,
      basisOf: basisOf,
      corrections: [
        for (final correction in AllergenCorrection.of(recipe))
          if (correction.sender != CorrectionSender.viewer) correction,
      ],
      onResetAllergenOverride: onResetAllergenOverride,
      onConfirmAllergen: onConfirmAllergen,
      choiceOf: choices?.choiceOf,
      showCoverage: tagResult.coverage < 1.0,
      nameUnknownFoods: !recipe.hasMissingParts,
      unknownFoods: RecipeUnknownFoods.appliesTo(recipe)
          ? RecipeUnknownFoods(recipe: recipe, canAnswer: canAnswerFoods)
          : null,
      isDegraded: isTaggingDegraded,
    );
  }

  /// The share of known ingredients as the reader's household has it: a food
  /// they have explained is no longer unknown to them.
  TagResult _asRead(TagResult result) {
    final reading = result.household;
    if (reading == null || !HouseholdAnswers.allCurrent(reading)) return result;
    return result.copyWith(
      coverage: reading.coverage,
      unknownIngredients: RecipeUnknownFoods.unexplained(recipe),
    );
  }
}
