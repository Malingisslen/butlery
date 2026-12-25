import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_ingredient_lists.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// What the sheet shows instead of the table when too much of the recipe is
/// missing for a figure to be honest: the reason, the lines to fill in, then
/// the lines the recipe gives no amount for.
class NutritionUnreliableSection extends StatelessWidget {
  const NutritionUnreliableSection({
    super.key,
    required this.missing,
    required this.onPick,
    required this.onEnterAmount,
    this.answers,
    this.notIncluded = const [],
    this.tooMuchNotIncluded = false,
    this.reason = NutritionHiddenReason.missing,
  });

  final List<NutritionLine> missing;

  /// See [NutritionMissingList.answers].
  final HouseholdAnswersViewModel? answers;
  final NutritionHiddenReason reason;
  final List<NutritionLine> notIncluded;

  /// Adds the reason line saying many ingredients have no amount.
  final bool tooMuchNotIncluded;
  final void Function(NutritionLine line) onPick;
  final void Function(NutritionLine line) onEnterAmount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NutritionUnreliableBand(
          tooMuchNotIncluded: tooMuchNotIncluded,
          reason: reason,
        ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: AppDimensions.space16),
          NutritionMissingList(
            heading: context.l10n.nutritionFillInHeading,
            lines: missing,
            answers: answers,
            onPick: onPick,
            onEnterAmount: onEnterAmount,
          ),
        ],
        if (notIncluded.isNotEmpty) ...[
          const SizedBox(height: AppDimensions.space16),
          NutritionNotIncludedSection(lines: notIncluded),
        ],
      ],
    );
  }
}

/// The neutral raised band (same surface as the other info bands) with the
/// title and the way on read as one unit; the icon carries no meaning.
class NutritionUnreliableBand extends StatelessWidget {
  const NutritionUnreliableBand({
    super.key,
    this.tooMuchNotIncluded = false,
    this.reason = NutritionHiddenReason.missing,
  });

  final bool tooMuchNotIncluded;
  final NutritionHiddenReason reason;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('nutrition-unreliable-band'),
        constraints: const BoxConstraints(
          minHeight: AppDimensions.minTouchTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space12,
          vertical: AppDimensions.space8,
        ),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: ButleryIcon(ButleryIcons.info, color: cs.onSurface),
            ),
            const SizedBox(width: AppDimensions.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      l10n.nutritionUnreliableTitle,
                      style: AppTextStyles.titleBold.copyWith(
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    switch (reason) {
                      NutritionHiddenReason.missing =>
                        l10n.nutritionUnreliableBody,
                      NutritionHiddenReason.deepFried =>
                        l10n.nutritionUnreliableDeepFried,
                      NutritionHiddenReason.brine =>
                        l10n.nutritionUnreliableBrine,
                      NutritionHiddenReason.implausible =>
                        l10n.nutritionUnreliableImplausible,
                    },
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                  if (tooMuchNotIncluded)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppDimensions.space4,
                      ),
                      child: Text(
                        l10n.nutritionUnreliableNotIncluded,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
