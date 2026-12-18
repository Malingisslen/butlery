// lib/widgets/recipe/recipe_fact_row.dart
//
// The recipe page's facts as one quiet line: portions, rating and time, with
// "Markera som lagat" as a link under it and the last-cooked line below that.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/time_format_utils.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

class RecipeFactRow extends StatelessWidget {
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
    if (currentPortions > 0) {
      facts.add(
        ButleryFactButton(
          style: text,
          icon: ButleryIcons.user,
          label:
              '$currentPortions ${currentPortions == 1 ? l10n.recipePortionSingular : l10n.recipePortionAbbreviation}',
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
        if (facts.isNotEmpty) ButleryFactLine(children: facts),
        if (!publicCopy)
          // BUT-403: `btn-mark-cooked` identifier for browser a11y tree
          // queries; disabled after the first tap per calendar day.
          Semantics(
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
        if (!publicCopy && cookCount > 0 && lastCooked != null)
          ButleryTapTarget(
            semanticLabel: l10n.cookHistoryRecipeSummary(
              cookCount,
              DateFormat.MMMd(l10n.localeName).format(lastCooked),
            ),
            onTap: () => Navigator.of(context).pushNamed(Routes.cookHistory),
            child: Text(
              l10n.recipeLastCookedMeta(
                DateFormat.MMMd(l10n.localeName).format(lastCooked),
              ),
              style: metaStyle,
            ),
          ),
      ],
    );
  }
}
