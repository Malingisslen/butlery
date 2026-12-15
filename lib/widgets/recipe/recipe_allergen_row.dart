// lib/widgets/recipe/recipe_allergen_row.dart
//
// The allergen line under the recipe page's fact row (spår B 3c).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/error_text_style.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart'
    show AllergenDisclaimer;
import 'package:butlery/widgets/tagging/tag_result_display/choice_key_row.dart';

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

/// "Innehåller …" for the viewer's tracked allergens the recipe contains,
/// with the allergen disclaimer under it; nothing when it contains none of
/// them or allergens are hidden on recipe pages. Everything else about the
/// allergens, including whether they were checked, is in "Om receptet".
/// [onOpenAssessment] opens it; without it the line is text only.
class RecipeAllergenRow extends StatelessWidget {
  const RecipeAllergenRow({
    required this.recipe,
    required this.prefs,
    this.onOpenAssessment,
    this.freeWithChoice = const {},
    this.choiceOf,
    super.key,
  });

  static const containsKey = ValueKey('recipe-allergen-row');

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
    if (contained.isEmpty && choices.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (contained.isNotEmpty)
          // The CONTAINS badge's pair: the danger tint under onErrorContainer.
          _AllergenLine(
            key: containsKey,
            icon: ButleryIcons.triangleAlert,
            text: context.l10n.recipeAllergenRowContains(contained.join(', ')),
            fill: context.modeColors.surfaceTintDanger,
            ink: cs.onErrorContainer,
            style: errorTextStyle(cs, onRaised: true),
            onTap: onOpenAssessment,
          ),
        for (final row in choices)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: row,
          ),
        const Padding(
          padding: EdgeInsets.only(top: AppDimensions.space8),
          child: AllergenDisclaimer(),
        ),
      ],
    );
  }
}

/// One line: icon, text and, when it opens the assessment, a chevron.
class _AllergenLine extends StatelessWidget {
  const _AllergenLine({
    required this.icon,
    required this.text,
    required this.fill,
    required this.ink,
    required this.style,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String text;
  final Color fill;
  final Color ink;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppDimensions.radiusControl);
    final open = onTap;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space8,
      ),
      child: Row(
        children: [
          ButleryIcon(icon, size: AppDimensions.iconSize18, color: ink),
          const SizedBox(width: AppDimensions.space8),
          Expanded(child: Text(text, style: style)),
          if (open != null) ...[
            const SizedBox(width: AppDimensions.space8),
            ButleryIcon(
              ButleryIcons.chevronDown,
              size: AppDimensions.iconSize18,
              color: ink,
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: ButleryOutlinedBox(
        paintOnly: true,
        color: fill,
        radius: AppDimensions.radiusControl,
        child: open == null
            ? Semantics(container: true, child: content)
            : ButleryTapTarget(
                semanticLabel: context.l10n.a11yRecipeAllergenRowOpen,
                onTap: open,
                borderRadius: radius,
                surface: PressSurface.raised,
                child: content,
              ),
      ),
    );
  }
}
