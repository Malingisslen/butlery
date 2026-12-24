import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  final theme = AppTheme.darkTheme;
  final card = ModeColors.of(Brightness.dark).surfaceCard;
  const selected = {WidgetState.selected};

  test('dark: the chosen day and today can be seen on the card', () {
    final picker = theme.datePickerTheme;
    final fill = picker.dayBackgroundColor!.resolve(selected)!;
    expect(_contrast(fill, card), greaterThanOrEqualTo(3));
    for (final text in [
      picker.dayForegroundColor!,
      picker.todayForegroundColor!,
    ]) {
      expect(_contrast(text.resolve(selected)!, fill), greaterThan(4.5));
    }
    final today = picker.todayForegroundColor!.resolve({})!;
    expect(_contrast(today, card), greaterThanOrEqualTo(4.5));
  });

  test('dark: the dial hand and the chosen number can be seen', () {
    final picker = theme.timePickerTheme;
    final hand = picker.dialHandColor!;
    expect(
      _contrast(hand, picker.dialBackgroundColor!),
      greaterThanOrEqualTo(3),
    );
    for (final (text, fill) in [
      (picker.dialTextColor!, hand),
      (
        picker.hourMinuteTextColor!,
        WidgetStateProperty.resolveAs(picker.hourMinuteColor!, selected),
      ),
    ]) {
      expect(
        _contrast(WidgetStateProperty.resolveAs(text, selected), fill),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('the time digits use the app font in both modes', () {
    for (final t in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      expect(
        t.timePickerTheme.hourMinuteTextStyle!.fontFamily,
        AppTextStyles.family,
      );
    }
  });

  test('light: the calendar keeps the framework look', () {
    expect(
      AppTheme.lightTheme.datePickerTheme.dayBackgroundColor,
      isNull,
    );
  });
}
