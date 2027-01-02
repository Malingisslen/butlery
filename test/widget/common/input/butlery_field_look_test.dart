import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/theme/components/butlery_field_border.dart';

void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    final mode = theme.brightness.name;

    test('a $mode field is white with a shadow, no edge, red on error', () {
      final input = theme.inputDecorationTheme;
      final resting = input.enabledBorder! as ButleryFieldBorder;
      final error = input.errorBorder! as ButleryFieldBorder;

      expect(resting.borderSide, BorderSide.none);
      expect(resting.shadow, isNotNull);
      expect(
        resting.borderRadius,
        BorderRadius.circular(AppDimensions.radiusField),
      );
      expect(error.borderSide.color, theme.colorScheme.error);
      expect(input.helperStyle!.fontWeight, FontWeight.w400);
      expect(input.helperStyle!.color, theme.colorScheme.onSurfaceVariant);
      expect(
        WidgetStateProperty.resolveAs<Color?>(input.fillColor, {}),
        ModeColors.of(theme.brightness).surfaceCard,
      );
    });
  }
}
