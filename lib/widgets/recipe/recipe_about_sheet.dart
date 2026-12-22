// lib/widgets/recipe/recipe_about_sheet.dart
//
// The "Om receptet" sheet: the full allergen and diet assessment, the
// description, the tags and the person's own tags. Both the "Om receptet" row and the red allergen
// row at the head of the recipe page open it (Malin 2026-12-20).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart'
    show recipeAllergenStatusOf;
import 'package:butlery/widgets/recipe/recipe_personal_tags_row.dart';
import 'package:butlery/widgets/recipe/recipe_tags_row.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart'
    show ConfirmAllergen;
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

/// The body of the sheet, under its "Om receptet" head.
///
/// The assessment comes first so that "Ej kontrollerat", the degraded
/// tagger, outdated tags and unverified ingredient data are read before a
/// long description can push them below the fold.
///
/// The disclaimer: the sheet always carries it under the assessment, from
/// whichever row it was opened, because the sheet covers the page. The page
/// itself carries it only under the head rows (`RecipeAllergenRow`).
class RecipeAboutSheet extends StatelessWidget {
  const RecipeAboutSheet({
    required this.recipe,
    required this.prefs,
    this.onResetAllergenOverride,
    this.onConfirmAllergen,
    this.isTaggingDegraded = false,
    this.choices,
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

  /// Whether the sheet would hold anything: with allergens hidden on recipe
  /// pages it has only the description and the tags.
  static bool hasContent(Recipe recipe, UserAllergenPreferences prefs) =>
      prefs.showOnDetail ||
      recipe.description.isNotEmpty ||
      RecipeTagsRow.topTags(recipe).isNotEmpty ||
      (recipe.personalTagIds?.isNotEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasDescription = recipe.description.isNotEmpty;
    final hasTags = RecipeTagsRow.topTags(recipe).isNotEmpty;
    final hasPersonalTags = recipe.personalTagIds?.isNotEmpty ?? false;
    final blocks = <Widget>[
      if (prefs.showOnDetail) _assessment(context),
      if (hasDescription)
        Text(
          recipe.description,
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant),
        ),
      if (hasTags) RecipeTagsRow(recipe: recipe),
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
          const AllergenUncheckedMark(),
          const SizedBox(height: AppDimensions.space4),
          Text(
            context.l10n.allergenUncheckedDetail,
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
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
      tagResult: MissingPartGuard.capResult(recipe, tagResult),
      userAllergenPrefs: prefs.trackedAllergens,
      userDietaryPrefs: prefs.trackedDietary,
      allergenStatusOf: recipeAllergenStatusOf(recipe),
      dietaryStatusOf: (key) =>
          AllergenVerdict.forDietary(recipe, key).effective,
      corrections: AllergenCorrection.of(recipe),
      onResetAllergenOverride: onResetAllergenOverride,
      onConfirmAllergen: onConfirmAllergen,
      choiceOf: choices?.choiceOf,
      showCoverage: tagResult.coverage < 1.0,
      isDegraded: isTaggingDegraded,
    );
  }
}
