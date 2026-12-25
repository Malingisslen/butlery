// lib/widgets/recipe/recipe_allergen_row.dart
//
// The allergen tags under the recipe page's fact row (BUT-2483).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart'
    show AllergenDisclaimer;
import 'package:butlery/widgets/tagging/tag_result_display/choice_key_row.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart'
    show AllergenStatusOf, uncheckedAllergenKeys;
import 'package:butlery/widgets/tagging/tag_status_badge.dart';

/// The viewer's tracked allergens the recipe contains, in tracking order.
///
/// The same test as the ingredient-row hint on the page: the shared verdict,
/// so a manual "ok" hides an allergen here as it does everywhere else.
///
/// A key in [freeWithChoice] is one the page shows as "Blir … om du väljer …" (BUT-2483),
/// so it is not named as contained.
List<String> containedTrackedAllergens(
  Recipe recipe,
  Iterable<String> tracked, {
  Set<String> freeWithChoice = const {},
}) => [
  for (final key in tracked)
    if (!freeWithChoice.contains(key) &&
        AllergenVerdict.forAllergen(recipe, key).effective == TriState.contains)
      key,
];

/// What the recipe page and its "Om receptet" sheet show for an allergen:
/// the shared verdict, so the page and the sheet read the same status.
AllergenStatusOf recipeAllergenStatusOf(Recipe recipe) =>
    (key) => AllergenVerdict.forAllergen(recipe, key).effective;

/// The viewer's tracked allergens whose verdict is not known, in tracking
/// order: the ones the sheet's "Ej kontrollerat" stands for. The verdict
/// reads a stale, partly read or missing-part FREE as UNKNOWN, and a recipe
/// without a tag result as UNKNOWN for every key without a manual answer.
List<String> uncheckedTrackedAllergens(
  Recipe recipe,
  Iterable<String> tracked,
) => uncheckedAllergenKeys(tracked, recipeAllergenStatusOf(recipe));

/// The viewer's tracked allergens the page shows as "Blir … om du väljer …": these stay
/// visible in the head, since the recipe does contain them unless the choice
/// is made.
List<String> choiceTrackedAllergens(
  Iterable<String> tracked,
  Set<String> freeWithChoice,
) => [
  for (final key in tracked)
    if (freeWithChoice.contains(key)) key,
];

/// The viewer's tracked allergens as small tags under the facts (BUT-2483):
/// red for one the recipe contains, neutral for one whose verdict is not
/// known, then "Blir … om du väljer …" for one that rests on a choice. Every
/// one of them is drawn and wraps; none is counted or folded away. Nothing is
/// drawn when none applies or allergens are hidden on recipe pages.
///
/// The whole area is one button that opens the sheet holding the rest of the
/// assessment and [AllergenDisclaimer] ([onOpenAssessment]), and says
/// "Automatiskt bedömt, läs förpackningen" under the tags. Without that way to
/// the full text the full disclaimer is drawn here instead (Malin 2026-12-22).
class RecipeAllergenRow extends StatelessWidget {
  const RecipeAllergenRow({
    required this.recipe,
    required this.prefs,
    this.onOpenAssessment,
    this.freeWithChoice = const {},
    this.choiceOf,
    super.key,
  });

  /// The tag for one allergen.
  static ValueKey<String> tagKey(String allergen) =>
      ValueKey('recipe-allergen-tag-$allergen');

  final Recipe recipe;
  final UserAllergenPreferences prefs;
  final VoidCallback? onOpenAssessment;
  final Set<String> freeWithChoice;
  final ChoiceDisplayOf? choiceOf;

  @override
  Widget build(BuildContext context) {
    if (!prefs.showOnDetail) return const SizedBox.shrink();
    final contained = containedTrackedAllergens(
      recipe,
      prefs.trackedAllergens,
      freeWithChoice: freeWithChoice,
    );
    final choices = [
      for (final key in choiceTrackedAllergens(
        prefs.trackedAllergens,
        freeWithChoice,
      ))
        if (choiceOf?.call(ChoiceKeyKind.allergen, key) case final choice?)
          ChoiceKeyRow(
            kind: ChoiceKeyKind.allergen,
            keyName: key,
            choice: choice,
          ),
    ];
    final unchecked = uncheckedTrackedAllergens(recipe, prefs.trackedAllergens);
    if (contained.isEmpty && choices.isEmpty && unchecked.isEmpty) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final open = onOpenAssessment;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (contained.isNotEmpty || unchecked.isNotEmpty)
          Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space4,
            children: [
              for (final key in contained)
                TagStatusBadge(
                  key: tagKey(key),
                  tone: TagStatusTone.danger,
                  icon: ButleryIcons.triangleAlert,
                  label: allergenLabel(l10n, key),
                  // The colour and the triangle say "contains" to the eye.
                  semanticLabel: l10n.recipeAllergenRowContains(
                    allergenLabel(l10n, key).toLowerCase(),
                  ),
                ),
              for (final key in unchecked)
                TagStatusBadge(
                  key: tagKey(key),
                  tone: TagStatusTone.neutral,
                  icon: ButleryIcons.info,
                  label: l10n.allergenTagUnchecked(allergenLabel(l10n, key)),
                  semanticLabel: l10n.allergenTagUnchecked(
                    allergenLabel(l10n, key),
                  ),
                ),
            ],
          ),
        ...choices,
        const SizedBox(height: AppDimensions.space4),
        if (open == null)
          const AllergenDisclaimer()
        else
          Text(
            l10n.recipeAllergenRowNote,
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
      ],
    );
    // The page leaves the room above, under the facts.
    final padded = Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space4),
      child: content,
    );
    if (open == null) return padded;
    return ButleryTapTarget(
      semanticLabel: l10n.a11yRecipeAllergenRowOpen,
      onTap: open,
      borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      child: padded,
    );
  }
}
