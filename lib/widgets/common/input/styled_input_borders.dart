// lib/widgets/common/input/styled_input_borders.dart
//
// The edges of a StyledInput: resting (none, a shadow), warning, error and
// disabled, round or square.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/components/butlery_field_border.dart';
import 'package:butlery/theme/components/input_themes.dart';

({
  InputBorder base,
  InputBorder resting,
  InputBorder error,
  InputBorder disabled,
})
styledInputBorders(
  BuildContext context, {
  required bool square,
  required bool showWarning,
}) {
  final cs = Theme.of(context).colorScheme;
  final radius = square
      ? BorderRadius.zero
      : BorderRadius.circular(AppDimensions.radiusField);
  final shadow = InputThemes.fieldShadowInk(cs.brightness);
  return (
    base: ButleryFieldBorder(
      borderRadius: radius,
      borderSide: BorderSide.none,
      shadow: shadow,
    ),
    resting: ButleryFieldBorder(
      borderRadius: radius,
      borderSide: showWarning
          ? BorderSide(
              color: context.modeColors.warning,
              width: AppDimensions.borderWidthStandard,
            )
          : BorderSide.none,
      shadow: shadow,
    ),
    error: ButleryFieldBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: cs.error,
        width: AppDimensions.borderWidthOutlinedEdge,
      ),
      shadow: shadow,
    ),
    disabled: ButleryFieldBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: AppModeColors.surfaceDisabled(cs.brightness),
        width: AppDimensions.borderWidthStandard,
      ),
    ),
  );
}
