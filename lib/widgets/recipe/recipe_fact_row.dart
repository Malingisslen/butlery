// lib/widgets/recipe/recipe_fact_row.dart
//
// The line under the recipe's title: rating, time, times cooked and the
// nutrition link, with the source to the right. It moves to its own line when it does not fit.

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/time_format_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

class RecipeFactRow extends StatelessWidget {
  // The facts are drawn tight; the gaps around them are hit area.
  static const _factReach = EdgeInsets.symmetric(
    vertical: AppDimensions.space8,
  );

  const RecipeFactRow({
    required this.viewModel,
    required this.publicCopy,
    required this.onOpenRating,
    required this.onMarkCooked,
    this.source,
    this.nutritionLink,
    super.key,
  });

  final RecipeDetailViewModel viewModel;
  final bool publicCopy;
  final VoidCallback onOpenRating;
  final VoidCallback onMarkCooked;

  /// The "Näringsvärden" link, the last of the facts (R-53).
  final Widget? nutritionLink;

  /// "Från …", drawn to the right of the facts.
  final Widget? source;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final recipe = viewModel.recipe;
    final l10n = context.l10n;
    const style = ButleryFactButtonStyle.strong;

    final facts = <Widget>[];
    // No ratings on an invited recipe (R-72).
    if (!publicCopy && recipe.invitation == null) {
      final rating = recipe.rating ?? 0;
      facts.add(
        ButleryFactButton(
          style: style,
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

    final minutes = recipe.timeMinutes ?? 0;
    if (minutes > 0) {
      facts.add(
        Text(
          TimeFormatUtils.formatCookingTime(minutes),
          style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
        ),
      );
    }

    if (!publicCopy) {
      final cookedToday = viewModel.wasCookedToday;
      final cookCount = recipe.cookCount;
      // BUT-403: `btn-mark-cooked` identifier for browser a11y tree queries;
      // disabled after the first tap per calendar day.
      facts.add(
        Semantics(
          identifier: 'btn-mark-cooked',
          button: true,
          enabled: !cookedToday,
          child: ButleryFactButton(
            key: const ValueKey('test-recipe-detail-mark-cooked'),
            style: style,
            label: cookCount > 0
                ? l10n.recipeCookedTimesShort(cookCount)
                : l10n.recipeCookedToday,
            semanticLabel: l10n.recipeCookedToday,
            onPressed: cookedToday ? null : onMarkCooked,
          ),
        ),
      );
    }

    if (nutritionLink case final link?) facts.add(link);

    if (facts.isEmpty && source == null) return const SizedBox.shrink();
    return ButleryExpandedHitArea(
      reach: _factReach,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppDimensions.space12,
          runSpacing: AppDimensions.space8,
          children: [
            ButleryFactLine(children: facts),
            ?source,
          ],
        ),
      ),
    );
  }
}
