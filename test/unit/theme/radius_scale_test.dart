/// Pins the theme layer to the radius scale in tokens.json space.radius.
///
/// Buttons are 10, fields 12, cards 12, chips pill, sheets round only their
/// top edge at 22, dialogs are 18, snackbars 14, the create button is a
/// circle. Radius does not depend on the mode, so every assertion runs for
/// both themes.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_theme.dart';

BorderRadius _radiusOf(OutlinedBorder? shape) {
  expect(shape, isA<RoundedRectangleBorder>());
  return (shape! as RoundedRectangleBorder).borderRadius.resolve(
    TextDirection.ltr,
  );
}

OutlinedBorder? _buttonShape(ButtonStyle? style) =>
    style?.shape?.resolve(<WidgetState>{});

void main() {
  const button = BorderRadius.all(Radius.circular(10));
  const field = BorderRadius.all(Radius.circular(12));
  const dialog = BorderRadius.all(Radius.circular(18));
  const snackBar = BorderRadius.all(Radius.circular(14));
  const card = BorderRadius.all(Radius.circular(12));

  for (final entry in {
    'light': AppTheme.lightTheme,
    'dark': AppTheme.darkTheme,
  }.entries) {
    final mode = entry.key;
    final theme = entry.value;

    group('radius scale in the $mode theme', () {
      test('buttons take the button radius, 10', () {
        expect(
          _radiusOf(_buttonShape(theme.elevatedButtonTheme.style)),
          button,
        );
        expect(
          _radiusOf(_buttonShape(theme.filledButtonTheme.style)),
          button,
        );
        expect(
          _radiusOf(_buttonShape(theme.outlinedButtonTheme.style)),
          button,
        );
        expect(_radiusOf(_buttonShape(theme.textButtonTheme.style)), button);
      });

      test('fields take the field radius, 12, in every border state', () {
        final input = theme.inputDecorationTheme;
        for (final border in [
          input.border,
          input.enabledBorder,
          input.focusedBorder,
          input.errorBorder,
          input.focusedErrorBorder,
        ]) {
          expect(border, isA<OutlineInputBorder>());
          expect((border! as OutlineInputBorder).borderRadius, field);
        }
      });

      test('cards take the card radius, 12', () {
        expect(_radiusOf(theme.cardTheme.shape as OutlinedBorder?), card);
      });

      test('chips are pills', () {
        expect(
          _radiusOf(theme.chipTheme.shape),
          const BorderRadius.all(Radius.circular(999)),
        );
      });

      test('sheets round the top edge at 22 and keep the bottom sharp', () {
        final radius = _radiusOf(
          theme.bottomSheetTheme.shape as OutlinedBorder?,
        );
        expect(radius.topLeft, const Radius.circular(22));
        expect(radius.topRight, const Radius.circular(22));
        expect(radius.bottomLeft, Radius.zero);
        expect(radius.bottomRight, Radius.zero);
      });

      // P7-U04 (Q10).
      test('dialogs take the dialog radius, 18', () {
        expect(_radiusOf(theme.dialogTheme.shape as OutlinedBorder?), dialog);
      });

      test('snackbars take the snackbar radius, 14', () {
        expect(
          _radiusOf(theme.snackBarTheme.shape as OutlinedBorder?),
          snackBar,
        );
      });

      test('the create button is round', () {
        expect(theme.floatingActionButtonTheme.shape, isA<CircleBorder>());
      });

      test('the checkbox is round', () {
        expect(theme.checkboxTheme.shape, isA<CircleBorder>());
      });
    });
  }
}
