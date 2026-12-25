import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';
import 'package:butlery/widgets/tagging/allergen_correction_line.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';
import 'package:butlery/widgets/tagging/tag_result_display/tag_coverage_section.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// Displays the full tag result from the tagging system.
///
/// Shows allergen status, dietary status, and coverage information.
/// Can be filtered by user preferences to only show relevant allergens.
class TagResultDisplay extends StatelessWidget {
  /// The tag result to display.
  final TagResult tagResult;

  /// Allergen keys the user wants to track (considers only these).
  /// Null — and, here, an EMPTY set — mean every allergen the tagger settled.
  final Set<String>? userAllergenPrefs;

  /// Dietary keys the user wants to track.
  /// If null, shows the diets the recipe suits.
  final Set<String>? userDietaryPrefs;

  /// Whether to show coverage information.
  final bool showCoverage;

  /// The ingredients the app does not know, with the way to say what they
  /// are. Null counts them instead.
  final Widget? unknownFoods;

  /// False where something else than an unknown ingredient also keeps a key
  /// unchecked, such as a missing part. Outdated and failed tags never name
  /// one.
  final bool nameUnknownFoods;

  /// Callback to trigger retagging when version is outdated.
  final VoidCallback? onRetagRequested;

  /// Whether the tagging system is in degraded mode (config validation failed).
  final bool isDegraded;

  /// Status to show per allergen; on a recipe, `AllergenVerdict.effective`.
  final AllergenStatusOf allergenStatusOf;

  /// Status to show per diet; on a recipe, `AllergenVerdict.effective`.
  final AllergenStatusOf dietaryStatusOf;

  /// Corrections with a line of their own under the rows. The reader's own
  /// are said in the row they changed; see [overrides].
  final List<AllergenCorrection> corrections;

  /// The recipe's manual corrections; a key [basisOf] says the reader changed
  /// gets a row even when it is not tracked.
  final TagOverrides? overrides;

  /// What a status rests on when it is not the app's reading alone.
  final StatusBasisOf? basisOf;

  /// Removes the user's override for one allergen. Null hides the button.
  final ValueChanged<String>? onResetAllergenOverride;

  /// Stores the user's yes to someone else's "free from", or takes it back.
  /// Null hides the buttons.
  final ConfirmAllergen? onConfirmAllergen;

  /// False where the page shows [AllergenDisclaimer] itself, so it is read
  /// once.
  final bool showDisclaimer;

  /// A key this answers for is shown as "Blir … om du väljer …" with its reason in
  /// place of its status (BUT-2483). Null shows every key by its status.
  final ChoiceDisplayOf? choiceOf;

  const TagResultDisplay({
    super.key,
    required this.tagResult,
    this.userAllergenPrefs,
    this.userDietaryPrefs,
    this.showCoverage = true,
    this.unknownFoods,
    this.nameUnknownFoods = true,
    this.onRetagRequested,
    this.isDegraded = false,
    required this.allergenStatusOf,
    required this.dietaryStatusOf,
    this.corrections = const [],
    this.overrides,
    this.basisOf,
    this.onResetAllergenOverride,
    this.onConfirmAllergen,
    this.showDisclaimer = true,
    this.choiceOf,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Degraded mode warning when tag config validation failed
        if (isDegraded) ...[
          _buildDegradedWarning(context),
          const SizedBox(height: AppDimensions.space8),
        ],

        // Version mismatch indicator (if outdated)
        if (tagResult.needsRetagging && !tagResult.hasFailed) ...[
          _buildRetagIndicator(context),
          const SizedBox(height: AppDimensions.space8),
        ],

        StatusRows(
          tagResult: tagResult,
          trackedAllergens: userAllergenPrefs,
          trackedDiets: userDietaryPrefs,
          allergenStatusOf: allergenStatusOf,
          dietaryStatusOf: dietaryStatusOf,
          overrides: overrides,
          basisOf: basisOf,
          choiceOf: choiceOf,
          unknownFoods:
              nameUnknownFoods &&
                  tagResult.coverage < 1.0 &&
                  !tagResult.needsRetagging
              ? tagResult.unknownIngredients
              : const [],
        ),
        for (final correction in corrections)
          AllergenCorrectionLine(
            correction: correction,
            onReset: onResetAllergenOverride,
            onConfirm: onConfirmAllergen,
          ),

        // Draft ingredient warning
        if (tagResult.hasDraftIngredients) ...[
          const SizedBox(height: AppDimensions.space8),
          _buildDraftWarning(context),
        ],

        // Coverage section
        if (showCoverage) ...[
          const SizedBox(height: AppDimensions.space12),
          TagCoverageSection(
            tagResult: tagResult,
            showUnknownCount: unknownFoods == null,
          ),
        ],

        if (unknownFoods case final unknownFoods?) ...[
          const SizedBox(height: AppDimensions.space8),
          unknownFoods,
        ],

        if (showDisclaimer) ...[
          const SizedBox(height: AppDimensions.space12),
          const Padding(
            padding: EdgeInsets.only(top: AppDimensions.space4),
            child: AllergenDisclaimer(),
          ),
        ],
      ],
    );
  }

  Widget _buildRetagIndicator(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final warningColor = AppModeColors.textWarning(cs.brightness);
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space8),
      decoration: BoxDecoration(
        color: context.modeColors.surfaceTintWarning,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.refreshCw,
            color: warningColor,
            size: AppDimensions.iconSize18,
          ),
          const SizedBox(width: AppDimensions.space4),
          Expanded(
            child: Text(
              context.l10n.tagResultOutdated,
              style: AppTextStyles.bodySmall.copyWith(
                color: warningColor,
              ),
            ),
          ),
          if (onRetagRequested != null)
            ButleryTextButton(
              onPressed: onRetagRequested,
              label: context.l10n.commonUpdate,
              dense: true,
            ),
        ],
      ),
    );
  }

  Widget _buildDraftWarning(BuildContext context) {
    return InlineWarning(
      icon: ButleryIcons.info,
      color: context.modeColors.warning,
      textColor: AppModeColors.textWarning(Theme.of(context).brightness),
      text: context.l10n.ingredientDataUnverified,
    );
  }

  Widget _buildDegradedWarning(BuildContext context) {
    return InlineWarning(
      icon: ButleryIcons.triangleAlert,
      color: Theme.of(context).colorScheme.error,
      text: context.l10n.taggingDegradedWarning,
    );
  }
}

class AllergenDisclaimer extends StatelessWidget {
  const AllergenDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ButleryIcon(
          ButleryIcons.info,
          size: AppDimensions.iconSize14,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: AppDimensions.space4),
        Expanded(
          child: Text(
            context.l10n.allergenDisclaimer,
            style: AppTextStyles.bodySmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
