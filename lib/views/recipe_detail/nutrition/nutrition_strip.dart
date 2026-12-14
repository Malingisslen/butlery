import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_format.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';

/// Kcal, protein, carbohydrates and fat under the recipe's title, with how
/// much of the recipe the numbers cover. Shown only when the user turned the
/// setting on; says so instead when the figure is not reliable, and is
/// hidden when the recipe has nothing to count.
class NutritionStrip extends StatelessWidget {
  const NutritionStrip({super.key, required this.viewModel});

  final NutritionViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final summary = viewModel.summary;
    final values = viewModel.stripValues;
    if (summary == null || summary.countableLines == 0) {
      return const SizedBox.shrink();
    }
    if (!summary.isReliable) {
      return _UnreliableStrip(
        onTap: () => showNutritionSheet(context, viewModel: viewModel),
      );
    }
    if (values == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final basis = NutritionFormat.basisPhrase(context, viewModel.stripBasis);
    String grams(double v) => NutritionFormat.number(context, v);

    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Column(
        key: const ValueKey('nutrition-strip'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppDimensions.space24,
            runSpacing: AppDimensions.space8,
            children: [
              _StripCell(
                value: NutritionFormat.number(context, values.kcal, kcal: true),
                label: l10n.nutritionStripKcal,
                semanticLabel: l10n.a11yNutritionStripKcal(
                  NutritionFormat.number(context, values.kcal, kcal: true),
                  basis,
                ),
              ),
              _StripCell(
                value: l10n.nutritionValueGrams(grams(values.protein)),
                label: l10n.nutritionStripProtein,
                semanticLabel: l10n.a11yNutritionStripGrams(
                  l10n.nutritionProtein,
                  grams(values.protein),
                  basis,
                ),
              ),
              _StripCell(
                value: l10n.nutritionValueGrams(grams(values.carbs)),
                label: l10n.nutritionStripCarbs,
                semanticLabel: l10n.a11yNutritionStripGrams(
                  l10n.nutritionCarbs,
                  grams(values.carbs),
                  basis,
                ),
              ),
              _StripCell(
                value: l10n.nutritionValueGrams(grams(values.fat)),
                label: l10n.nutritionStripFat,
                semanticLabel: l10n.a11yNutritionStripGrams(
                  l10n.nutritionFat,
                  grams(values.fat),
                  basis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            summary.estimatedLines > 0
                ? l10n.nutritionCoverageWithEstimates(
                    summary.countedLines,
                    summary.countableLines,
                    summary.estimatedLines,
                  )
                : l10n.nutritionCoverage(
                    summary.countedLines,
                    summary.countableLines,
                  ),
            style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
          ),
        ],
      ),
    );
  }
}

class _UnreliableStrip extends StatelessWidget {
  const _UnreliableStrip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Semantics(
        key: const ValueKey('nutrition-strip'),
        button: true,
        label: l10n.a11yNutritionStripUnreliable,
        excludeSemantics: true,
        onTap: onTap,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
                minWidth: double.infinity,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.nutritionStripUnreliable,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripCell extends StatelessWidget {
  const _StripCell({
    required this.value,
    required this.label,
    required this.semanticLabel,
  });

  final String value;
  final String label;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
          ),
          Text(
            label,
            style: AppTextStyles.labelMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
