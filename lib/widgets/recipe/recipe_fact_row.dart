// lib/widgets/recipe/recipe_fact_row.dart
//
// The recipe page's facts as one quiet line: portions, rating and time, with
// "Markera som lagat" as a link under it and the last-cooked line below that.

import 'package:flutter/material.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/utils/time_format_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

class RecipeFactRow extends StatelessWidget {
  // The facts, the cook link and the last-cooked line are drawn tight and
  // share the gaps between them as hit area.
  static const _factReach = EdgeInsets.only(bottom: AppDimensions.space4);
  static const _linkReach = EdgeInsets.only(
    top: AppDimensions.space4,
    bottom: AppDimensions.space12,
  );
  static const _lastCookedReach = EdgeInsets.only(
    top: AppDimensions.space4,
    bottom: AppDimensions.space16,
  );

  const RecipeFactRow({
    required this.viewModel,
    required this.currentPortions,
    required this.publicCopy,
    required this.onOpenNutrition,
    required this.onOpenRating,
    required this.onMarkCooked,
    super.key,
  });

  final RecipeDetailViewModel viewModel;
  final int currentPortions;
  final bool publicCopy;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenRating;
  final VoidCallback onMarkCooked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final recipe = viewModel.recipe;
    final l10n = context.l10n;
    const text = ButleryFactButtonStyle.text;

    final facts = <Widget>[];
    // The scale base falls back to 1 for a recipe that never named its
    // portions; the page must not present that 1 as a fact.
    final portionsKnown = (recipe.portions ?? 0) > 0;
    if (currentPortions > 0) {
      facts.add(
        ButleryFactButton(
          style: text,
          icon: ButleryIcons.user,
          label: !portionsKnown
              ? l10n.recipePortionsUnknown
              : '$currentPortions ${currentPortions == 1 ? l10n.recipePortionSingular : l10n.recipePortionAbbreviation}',
          semanticLabel: l10n.nutritionButton,
          onPressed: onOpenNutrition,
        ),
      );
    }
    if (!publicCopy) {
      final rating = recipe.rating ?? 0;
      facts.add(
        ButleryFactButton(
          style: text,
          icon: rating > 0 ? ButleryIcons.star : ButleryIcons.starOutline,
          tone: rating > 0
              ? ButleryFactButtonTone.rating
              : ButleryFactButtonTone.neutral,
          label: rating > 0
              ? TextFormatting.formatFractional(rating)
              : l10n.recipeRatingUnrated,
          semanticLabel: l10n.recipeRatingSheetTitle,
          onPressed: onOpenRating,
        ),
      );
    }

    final lastCooked = recipe.lastCookedAt;
    final minutes = recipe.timeMinutes ?? 0;
    final metaStyle = AppTextStyles.bodySmall.copyWith(
      color: cs.onSurfaceVariant,
    );
    if (minutes > 0) {
      facts.add(
        Text(TimeFormatUtils.formatCookingTime(minutes), style: metaStyle),
      );
    }

    final cookedToday = viewModel.wasCookedToday;
    final cookCount = recipe.cookCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (facts.isNotEmpty)
          ButleryExpandedHitArea(
            reach: _factReach,
            child: ButleryFactLine(children: facts),
          ),
        if (!publicCopy) const SizedBox(height: AppDimensions.space8),
        if (!publicCopy)
          // BUT-403: `btn-mark-cooked` identifier for browser a11y tree
          // queries; disabled after the first tap per calendar day.
          ButleryExpandedHitArea(
            reach: _linkReach,
            child: Semantics(
              identifier: 'btn-mark-cooked',
              button: true,
              enabled: !cookedToday,
              child: ButleryFactButton(
                key: const ValueKey('test-recipe-detail-mark-cooked'),
                style: ButleryFactButtonStyle.link,
                icon: ButleryIcons.circleCheck,
                tone: ButleryFactButtonTone.success,
                label: cookCount > 0
                    ? l10n.recipeCookedCount(cookCount)
                    : l10n.recipeCookedToday,
                semanticLabel: l10n.recipeCookedToday,
                onPressed: cookedToday ? null : onMarkCooked,
              ),
            ),
          ),
        if (!publicCopy && cookCount > 0 && lastCooked != null)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space16),
            child: ButleryExpandedHitArea(
              reach: _lastCookedReach,
              child: ButleryTapTarget(
                tight: true,
                semanticLabel: l10n.cookHistoryRecipeSummary(
                  cookCount,
                  ContextualTimeFormatter.shortDate(
                    lastCooked,
                    localeName: l10n.localeName,
                  ),
                ),
                onTap: () =>
                    Navigator.of(context).pushNamed(Routes.cookHistory),
                child: Text(
                  l10n.recipeLastCookedMeta(
                    ContextualTimeFormatter.shortDate(
                      lastCooked,
                      localeName: l10n.localeName,
                    ),
                  ),
                  style: metaStyle,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
