// lib/widgets/import/components/step_progress_indicator.dart

import 'package:flutter/material.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';

/// Progress indicator showing step completion status.
class StepProgressIndicator extends StatelessWidget {
  final int currentStep;
  final int totalSteps;

  const StepProgressIndicator({
    super.key,
    required this.currentStep,
    required this.totalSteps,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: AppDimensions.paddingSymmetric16x12,
      child: Row(
        children: [
          for (int i = 1; i <= totalSteps; i++) ...[
            if (i > 1)
              Expanded(
                child: Container(
                  height: 2,
                  color: i <= currentStep
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.outlineVariant,
                ),
              ),
            _buildStepIndicator(
              stepNumber: i,
              isActive: i == currentStep,
              isCompleted: i < currentStep,
              theme: theme,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStepIndicator({
    required int stepNumber,
    required bool isActive,
    required bool isCompleted,
    required ThemeData theme,
  }) {
    final colorScheme = theme.colorScheme;

    Color backgroundColor;
    Color textColor;

    if (isCompleted) {
      backgroundColor = colorScheme.primary;
      textColor = colorScheme.onPrimary;
    } else if (isActive) {
      backgroundColor = colorScheme.primary;
      textColor = colorScheme.onPrimary;
    } else {
      backgroundColor = colorScheme.surfaceContainerHighest;
      textColor = colorScheme.onSurfaceVariant;
    }

    return ButleryDisc(
      size: AppDimensions.importStepDiscSize,
      color: backgroundColor,
      child: Center(
        child: isCompleted
            ? ButleryIcon(
                ButleryIcons.check,
                size: AppDimensions.iconSizeS,
                color: textColor,
              )
            : Text(
                '$stepNumber',
                style: AppTextStyles.badgeLarge.copyWith(
                  color: textColor,
                ),
              ),
      ),
    );
  }
}
