// The app's input theme draws the field (U-16): a white box with a soft
// shadow and no resting edge, surface.raised only when disabled, a 1.5 px
// danger edge in error.

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Color _fill(ThemeData t, Set<WidgetState> states) =>
    WidgetStateProperty.resolveAs(t.inputDecorationTheme.fillColor!, states);

BorderSide _side(InputBorder? b) => (b! as OutlineInputBorder).borderSide;

double _contrast(Color fg, Color bg) {
  final a = Color.alphaBlend(fg, bg).computeLuminance();
  final b = bg.computeLuminance();
  return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
}

void main() {
  for (final entry in {
    'light': AppTheme.lightTheme,
    'dark': AppTheme.darkTheme,
  }.entries) {
    final t = entry.value;
    final cs = t.colorScheme;
    final theme = t.inputDecorationTheme;

    group('${entry.key} field', () {
      test('rests white; surface.raised is the disabled fill', () {
        final white = ModeColors.of(cs.brightness).surfaceCard;
        expect(_fill(t, {}), white);
        expect(_fill(t, {WidgetState.focused}), white);
        expect(_fill(t, {WidgetState.disabled}), cs.surfaceContainerHighest);
      });

      test('the hint and the typed text reach 4.5:1 on the resting fill', () {
        final fill = _fill(t, {});
        for (final color in [theme.hintStyle!.color!, cs.onSurface]) {
          expect(_contrast(color, fill), greaterThanOrEqualTo(4.5));
        }
      });

      test('has no resting edge', () {
        expect(_side(theme.enabledBorder), BorderSide.none);
        expect(_side(theme.focusedBorder), BorderSide.none);
      });

      test('hover is a step of its own, away from the resting fill', () {
        expect(theme.hoverColor, isNot(_fill(t, {})));
        expect(
          _side(theme.disabledBorder).color,
          AppModeColors.surfaceDisabled(cs.brightness),
        );
      });

      test('an error is a 1.5 px danger edge', () {
        final side = _side(theme.errorBorder);
        expect(side.color, cs.error);
        expect(side.width, AppDimensions.borderWidthOutlinedEdge);
      });
    });
  }
}
