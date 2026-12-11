// lib/widgets/recipe/recipe_allergen_row.dart
//
// The allergen lines under the recipe page's fact row (spår B 3c).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/error_text_style.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart'
    show AllergenDisclaimer, hasUncheckedAllergens;

/// The viewer's tracked allergens the recipe contains, in tracking order.
///
/// The same test as the ingredient-row hint on the page: the shared verdict,
/// so a manual "ok" hides an allergen here as it does everywhere else.
List<String> containedTrackedAllergens(
  Recipe recipe,
  Iterable<String> tracked,
) => [
  for (final key in tracked)
    if (AllergenVerdict.forAllergen(recipe, key).effective == TriState.contains)
      key,
];

/// The viewer's tracked allergens the recipe has not settled, in tracking
/// order.
List<String> uncheckedTrackedAllergens(
  Recipe recipe,
  Iterable<String> tracked,
) => [
  for (final key in tracked)
    if (AllergenVerdict.forAllergen(recipe, key).effective == TriState.unknown)
      key,
];

/// Whether the assessment says "Ej kontrollerat": the same test
/// [TagResultDisplay] applies, on the same capped result.
bool showsUnchecked(Recipe recipe, Set<String> tracked) {
  final tagResult = recipe.tagResult;
  if (tagResult == null) return true;
  return hasUncheckedAllergens(
    MissingPartGuard.capResult(recipe, tagResult),
    tracked,
    statusOf: (key) => AllergenVerdict.forAllergen(recipe, key).effective,
  );
}

/// The lines about the recipe's allergens the head of the page shows, each
/// only when it applies; nothing when allergens are hidden on recipe pages.
/// In order: "Innehåller …" (danger), tagging degraded (danger), "Ej
/// kontrollerat" (neutral), outdated tags not already shown as unchecked
/// (warning), unverified ingredient data (warning); then the allergen
/// disclaimer. [onOpenAssessment] opens the full assessment; without it the
/// lines are text only.
class RecipeAllergenRow extends StatelessWidget {
  const RecipeAllergenRow({
    required this.recipe,
    required this.prefs,
    this.isTaggingDegraded = false,
    this.onOpenAssessment,
    super.key,
  });

  static const containsKey = ValueKey('recipe-allergen-row');
  static const degradedKey = ValueKey('recipe-allergen-degraded-row');
  static const uncheckedKey = ValueKey('recipe-allergen-unchecked-row');
  static const outdatedKey = ValueKey('recipe-allergen-outdated-row');
  static const draftKey = ValueKey('recipe-allergen-draft-row');

  final Recipe recipe;
  final UserAllergenPreferences prefs;

  /// The tagging config failed validation, so no verdict can be trusted.
  final bool isTaggingDegraded;
  final VoidCallback? onOpenAssessment;

  @override
  Widget build(BuildContext context) {
    if (!prefs.showOnDetail) return const SizedBox.shrink();
    final tracked = prefs.trackedAllergens;
    final tagResult = recipe.tagResult;
    final contained = containedTrackedAllergens(recipe, tracked);
    final unchecked = showsUnchecked(recipe, tracked);
    // The same conditions as the indicators in TagResultDisplay. A stale
    // FREE already reads as UNKNOWN in the verdict and so shows as unchecked;
    // the outdated line is for when nothing else says so.
    final outdated =
        tagResult != null &&
        tagResult.needsRetagging &&
        !tagResult.hasFailed &&
        !unchecked;
    final draft = tagResult != null && tagResult.hasDraftIngredients;

    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    // The CONTAINS badge's pair: the danger tint under onErrorContainer.
    final dangerFill = context.modeColors.surfaceTintDanger;
    final dangerStyle = errorTextStyle(cs, onRaised: true);
    // The retag indicator's pair: the warning tint under text.warning.
    final warningFill = context.modeColors.surfaceTintWarning;
    final warningInk = AppModeColors.textWarning(cs.brightness);
    final warningStyle = AppTextStyles.bodySmall.copyWith(color: warningInk);

    final lines = <Widget>[
      if (contained.isNotEmpty)
        _AllergenLine(
          key: containsKey,
          icon: ButleryIcons.triangleAlert,
          text: l10n.recipeAllergenRowContains(contained.join(', ')),
          fill: dangerFill,
          ink: cs.onErrorContainer,
          style: dangerStyle,
          onTap: onOpenAssessment,
        ),
      if (isTaggingDegraded)
        _AllergenLine(
          key: degradedKey,
          icon: ButleryIcons.triangleAlert,
          text: l10n.taggingDegradedWarning,
          fill: dangerFill,
          ink: cs.onErrorContainer,
          style: dangerStyle,
          onTap: onOpenAssessment,
        ),
      if (unchecked)
        _AllergenLine(
          key: uncheckedKey,
          icon: ButleryIcons.info,
          text: _uncheckedText(context, tracked),
          // The "Ej kontrollerat" mark's neutral pair, outlined so it
          // still reads as a row on the raised head of a photo recipe.
          fill: cs.surfaceContainerHighest,
          ink: cs.onSurfaceVariant,
          border: cs.outlineVariant,
          style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          onTap: onOpenAssessment,
        ),
      if (outdated)
        _AllergenLine(
          key: outdatedKey,
          icon: ButleryIcons.refreshCw,
          text: l10n.tagResultOutdated,
          fill: warningFill,
          ink: warningInk,
          style: warningStyle,
          onTap: onOpenAssessment,
        ),
      if (draft)
        _AllergenLine(
          key: draftKey,
          icon: ButleryIcons.info,
          text: l10n.ingredientDataUnverified,
          fill: warningFill,
          ink: warningInk,
          style: warningStyle,
          onTap: onOpenAssessment,
        ),
    ];
    // Where the assessment's disclaimer stood before it moved into "Om
    // receptet": every tagged recipe, and an untagged one a manual "contains"
    // puts a line on. The page draws it only here.
    final disclaimer = tagResult != null || contained.isNotEmpty;
    if (lines.isEmpty && !disclaimer) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...lines,
        if (disclaimer)
          const Padding(
            padding: EdgeInsets.only(top: AppDimensions.space8),
            child: AllergenDisclaimer(),
          ),
      ],
    );
  }

  String _uncheckedText(BuildContext context, Set<String> tracked) {
    final l10n = context.l10n;
    final names = recipe.tagResult == null
        ? const <String>[]
        : uncheckedTrackedAllergens(recipe, tracked);
    return names.isEmpty
        ? l10n.allergenUncheckedLabel
        : l10n.recipeAllergenRowUnchecked(names.join(', '));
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
    this.border,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String text;
  final Color fill;
  final Color ink;
  final Color? border;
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
        borderColor: border,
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
