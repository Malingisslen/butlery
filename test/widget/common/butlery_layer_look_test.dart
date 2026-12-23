import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';

void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    test('${theme.brightness.name} dialogs and sheets take the page colour, '
        'round corners and no edge', () {
      final dialog = theme.dialogTheme.shape! as RoundedRectangleBorder;
      final sheet = theme.bottomSheetTheme.shape! as RoundedRectangleBorder;

      expect(theme.dialogTheme.backgroundColor, theme.colorScheme.surface);
      expect(
        theme.bottomSheetTheme.modalBackgroundColor,
        theme.colorScheme.surface,
      );
      expect(dialog.side, BorderSide.none);
      expect(sheet.side, BorderSide.none);
      expect(
        dialog.borderRadius,
        const BorderRadius.all(Radius.circular(AppDimensions.radiusDialog)),
      );
      expect(
        sheet.borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusSheet),
        ),
      );
    });
  }
}
