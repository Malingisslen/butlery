import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_format.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// One thin line of kcal, protein, carbohydrates and fat that opens the full
/// values. Shown only when the user turned the setting on; hidden while
/// nothing could be counted.
class NutritionStrip extends StatelessWidget {
  const NutritionStrip({
    super.key,
    required this.viewModel,
    required this.onTap,
  });

  final NutritionViewModel viewModel;

  /// Opens the nutrition sheet.
  final VoidCallback onTap;

  /// Whether there is anything to draw: the figures, or the line saying they
  /// are not reliable.
  static bool draws(NutritionViewModel viewModel) {
    final summary = viewModel.summary;
    if (summary == null ||
        summary.countableLines == 0 && !summary.tooMuchNotIncluded) {
      return false;
    }
    return !summary.isReliable || viewModel.stripValues != null;
  }

  @override
  Widget build(BuildContext context) {
    final summary = viewModel.summary;
    final values = viewModel.stripValues;
    // Nothing to count and nothing of weight left out (only salt, herbs or
    // non-food): no strip at all.
    if (summary == null ||
        summary.countableLines == 0 && !summary.tooMuchNotIncluded) {
      return const SizedBox.shrink();
    }
    if (!summary.isReliable) {
      viewModel.noteUnreliableShown();
      return _UnreliableStrip(onTap: onTap);
    }
    if (values == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final basis = NutritionFormat.basisPhrase(context, viewModel.stripBasis);
    final line = context.l10n.nutritionStripLine(
      NutritionFormat.number(context, values.kcal, kcal: true),
      NutritionFormat.number(context, values.protein),
      NutritionFormat.number(context, values.carbs),
      NutritionFormat.number(context, values.fat),
    );
    return Semantics(
      label: '$line, $basis',
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          key: const ValueKey('nutrition-strip'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                // Said first, so a narrow screen never cuts it off.
                viewModel.stripBasis == NutritionBasis.wholeRecipe
                    ? '${context.l10n.nutritionBasisWhole} · $line'
                    : line,
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Said instead of the figures when they are not reliable; opens the full
/// values, where the missing lines can be filled in.
class _UnreliableStrip extends StatelessWidget {
  const _UnreliableStrip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Semantics(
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
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.nutritionStripUnreliable,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
