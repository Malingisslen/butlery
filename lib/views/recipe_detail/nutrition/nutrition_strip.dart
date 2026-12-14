import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_format.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// One thin line of kcal, protein, carbohydrates and fat with an arrow to the
/// full values. Shown only when the user turned the setting on; hidden while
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

  @override
  Widget build(BuildContext context) {
    final summary = viewModel.summary;
    final values = viewModel.stripValues;
    if (summary == null || values == null || summary.countedLines == 0) {
      return const SizedBox.shrink();
    }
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
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          key: const ValueKey('nutrition-strip'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const ButleryChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
