// lib/widgets/recipe/recipe_allergen_row.dart
//
// The allergen lines under the recipe page's fact row (spår B 3c), the top of
// the card they share with the waiting row.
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
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart'
    show ButleryChevron;
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart'
    show AllergenDisclaimer, AllergenStatusOf, uncheckedAllergenKeys;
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

/// "Innehåller …" for the viewer's tracked allergens the recipe contains and
/// "Ej kontrollerat: …" for those whose verdict is not known; nothing when
/// neither applies or allergens are hidden on recipe pages. An unchecked
/// allergen must not be found only behind "Om receptet".
///
/// The top of a card the caller draws and clips: the lines run edge to edge
/// and have no corners or outer space of their own.
///
/// Says "Automatiskt bedömt, läs förpackningen" once, in a line that opens
/// the sheet holding the rest of the assessment and [AllergenDisclaimer]
/// ([onOpenAssessment]). Without that way to the full text the lines are text
/// only, and the full disclaimer is drawn here instead (Malin 2026-12-22).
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
  static const uncheckedKey = ValueKey('recipe-allergen-unchecked-row');

  /// The line with the short note alone, drawn when only choice rows show.
  static const noteKey = ValueKey('recipe-allergen-note-row');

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
    final note = open == null ? null : l10n.recipeAllergenRowNote;

    final lines = <Widget>[
      if (contained.isNotEmpty)
        // The CONTAINS badge's pair: the danger tint under onErrorContainer.
        _AllergenLine(
          key: containsKey,
          icon: ButleryIcons.triangleAlert,
          text: l10n.recipeAllergenRowContains(contained.join(', ')),
          note: note,
          fill: context.modeColors.surfaceTintDanger,
          ink: cs.onErrorContainer,
          style: AppTextStyles.titleBold,
          onTap: open,
        ),
      for (final row in choices)
        Padding(
          // The row brings space8 of its own at the top.
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.space16,
            AppDimensions.space4,
            AppDimensions.space16,
            AppDimensions.space12,
          ),
          child: row,
        ),
      if (unchecked.isNotEmpty)
        // The "Ej kontrollerat" badge's neutral pair, never a danger or
        // success colour: the verdict is not known either way.
        _AllergenLine(
          key: uncheckedKey,
          icon: ButleryIcons.info,
          text: l10n.recipeAllergenRowUnchecked(
            unchecked
                .map((key) => allergenLabel(l10n, key).toLowerCase())
                .join(', '),
          ),
          note: contained.isEmpty ? note : null,
          fill: cs.surfaceContainerHighest,
          ink: cs.onSurfaceVariant,
          style: AppTextStyles.titleMedium,
          onTap: open,
        ),
      if (note == null)
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
            vertical: AppDimensions.space12,
          ),
          child: AllergenDisclaimer(),
        )
      else if (contained.isEmpty && unchecked.isEmpty)
        // A choice row is no button, so the note is the way to the sheet.
        _AllergenLine(
          key: noteKey,
          icon: ButleryIcons.info,
          text: note,
          ink: cs.onSurfaceVariant,
          style: AppTextStyles.labelMedium,
          onTap: open,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, line) in lines.indexed) ...[
          // In dark mode the fills are too close to tell two lines apart.
          if (i > 0) const ButleryDivider(spacing: 1),
          line,
        ],
      ],
    );
  }
}

/// One line: icon, text with the short note under it, and, when it opens the
/// assessment, a chevron.
class _AllergenLine extends StatelessWidget {
  const _AllergenLine({
    required this.icon,
    required this.text,
    required this.ink,
    required this.style,
    this.note,
    this.fill,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String text;
  final String? note;
  final Color? fill;
  final Color ink;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final open = onTap;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      child: Row(
        children: [
          ButleryIcon(icon, size: AppDimensions.iconSize18, color: ink),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: style.copyWith(color: ink)),
                if (note case final note?)
                  Text(
                    note,
                    style: AppTextStyles.captionBase.copyWith(color: ink),
                  ),
              ],
            ),
          ),
          if (open != null) ...[
            const SizedBox(width: AppDimensions.space8),
            ButleryChevron(color: ink),
          ],
        ],
      ),
    );

    return ButleryOutlinedBox(
      paintOnly: true,
      color: fill,
      radius: 0,
      child: open == null
          ? Semantics(container: true, child: content)
          : ButleryTapTarget(
              semanticLabel: context.l10n.a11yRecipeAllergenRowOpen,
              onTap: open,
              surface: PressSurface.raised,
              child: content,
            ),
    );
  }
}
