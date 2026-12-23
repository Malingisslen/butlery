/// BUT-1237 and U-12: pins the global dialog contract. The shape takes
/// the dialog radius, 18
/// (tokens.json space.radius.dialog). Dialogs inherit it
/// from the theme; no dialog sets its own `shape:`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/components/navigation_themes.dart';

void main() {
  group('global dialogTheme (BUT-1237)', () {
    test('takes the dialog radius, 18, in light and dark', () {
      for (final brightness in Brightness.values) {
        final cs = ColorScheme.fromSeed(
          seedColor: Colors.green,
          brightness: brightness,
        );
        final theme = NavigationThemes.dialogTheme(cs);

        expect(theme.shape, isA<RoundedRectangleBorder>());
        final shape = theme.shape! as RoundedRectangleBorder;
        expect(
          shape.borderRadius,
          const BorderRadius.all(Radius.circular(18)),
          reason: '($brightness): the dialog box has border-radius 18px.',
        );
      }
    });

    test('background is the scheme surface (cream in the light scheme)', () {
      final cs = ColorScheme.fromSeed(seedColor: Colors.green);
      final theme = NavigationThemes.dialogTheme(cs);

      expect(
        theme.backgroundColor,
        cs.surface,
        reason:
            'dialog box renders on cream — '
            'cs.surface maps to cream in the app light scheme.',
      );
    });
  });
}
