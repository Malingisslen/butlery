/// Portioner | Tid, and under them "Ger" while the portions are not known.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_field.dart';

class PortionsAndTimeFields extends StatelessWidget {
  const PortionsAndTimeFields({
    required this.viewModel,
    required this.timeMinutesController,
    required this.yieldController,
    super.key,
  });

  static const yieldKey = ValueKey('recipeForm.yield');

  final RecipeFormViewModel viewModel;
  final TextEditingController? timeMinutesController;
  final TextEditingController? yieldController;

  double _textWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      // Merged as a Text widget merges it, or the measure comes out narrower
      // than what is drawn.
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final unknown = viewModel.portions == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            var width = (constraints.maxWidth - AppDimensions.space12) / 2;
            var stacked = false;
            // "Vet inte" needs more than a number: the stepper takes what it
            // needs, and the time moves below when that leaves it too little.
            if (unknown) {
              final needed =
                  2 * AppDimensions.minTouchTarget +
                  2 * AppDimensions.space12 +
                  _textWidth(
                    context,
                    l10n.portionsDontKnow,
                    AppTextStyles.bodyBold,
                  );
              final timeNeeds =
                  _textWidth(
                    context,
                    l10n.recipeTimeMinutes,
                    AppTextStyles.bodySmall,
                  ) +
                  2 * AppDimensions.space12;
              width = math.max(width, needed);
              stacked =
                  width + AppDimensions.space12 + timeNeeds >
                  constraints.maxWidth;
            }
            // One Flex for both, so a press does not rebuild either field.
            return Flex(
              direction: stacked ? Axis.vertical : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: stacked ? null : width,
                  child: RecipeFormPortionsField(
                    portions: viewModel.portions,
                    onChanged: viewModel.setPortions,
                    showWarning: viewModel.fieldsNeedingImprovement.contains(
                      'portions',
                    ),
                  ),
                ),
                const SizedBox.square(dimension: AppDimensions.space12),
                Flexible(
                  flex: stacked ? 0 : 1,
                  fit: stacked ? FlexFit.loose : FlexFit.tight,
                  child: StyledInput(
                    controller: timeMinutesController,
                    label: l10n.recipeTimeMinutes,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    onChanged: (value) =>
                        viewModel.setTimeMinutes(int.tryParse(value)),
                    showWarning: viewModel.fieldsNeedingImprovement.contains(
                      'totalTime',
                    ),
                    validator: FormValidators.cookingTime(),
                  ),
                ),
              ],
            );
          },
        ),
        if (unknown) ...[
          const SizedBox(height: AppDimensions.formBlockGap),
          StyledInput(
            key: yieldKey,
            controller: yieldController,
            label: l10n.recipeYieldOptionalLabel,
            hint: l10n.recipeYieldHint,
            textInputAction: TextInputAction.next,
            onChanged: viewModel.setYieldText,
            validator: FormValidators.combine([
              FormValidators.maxLength(
                RecipeCore.maxYieldLength,
                l10n.recipeYieldName,
              ),
              viewModel.state.recipeTextCheck(l10n.recipeYieldName),
            ]),
          ),
        ],
      ],
    );
  }
}
