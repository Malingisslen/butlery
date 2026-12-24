/// Themes for the framework pieces that float over the page or answer a text
/// gesture: text selection, tooltips and popup menus.
///
/// Without these the framework draws its own defaults: a cursor in
/// ColorScheme.primary (ink in both modes), a grey
/// tooltip and a Material popup surface.
library;

import 'package:flutter/material.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_colors_dark.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// Text selection, tooltip and popup menu themes, mode aware through
/// [ColorScheme].
class OverlayThemes {
  OverlayThemes._();

  /// Cursor and handles are text.primary (ink light, paper dark); the
  /// highlight is surface.textSelection, with text.primary standing on it.
  static TextSelectionThemeData textSelectionTheme(ColorScheme cs) {
    return TextSelectionThemeData(
      cursorColor: cs.onSurface,
      selectionHandleColor: cs.onSurface,
      selectionColor: AppModeColors.surfaceTextSelection(cs.brightness),
    );
  }

  /// The ink tooltip: surface.ink with paper text in both modes, like the ink
  /// snackbar, and the same 1 px border.subtle edge in dark where ink is a
  /// small step from the page.
  static TooltipThemeData tooltipTheme(ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    final ink = dark ? AppColorsDark.forestGreen : AppColors.forestGreen;
    final paper = dark ? AppColorsDark.textOnPrimary : AppColors.textOnPrimary;
    return TooltipThemeData(
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
        border: dark ? Border.all(color: AppColorsDark.creamDarker) : null,
      ),
      textStyle: AppTextStyles.bodySmall.copyWith(color: paper),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space8,
      ),
    );
  }

  /// A popup menu opens on surface.base, which is what its press fill
  /// assumes (press_fill_menu_test), with an edge and no shadow, so the dark
  /// menu has an edge against the dark page.
  static PopupMenuThemeData popupMenuTheme(ColorScheme cs) {
    return PopupMenuThemeData(
      color: cs.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: cs.outline),
        borderRadius: const BorderRadius.all(
          Radius.circular(AppDimensions.radiusControl),
        ),
      ),
      textStyle: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
    );
  }

  // The primary button's fill, which is ink light and green dark. ColorScheme
  // .primary is ink in both and disappears into the dark card.
  static Color _chosenFill(ColorScheme cs) =>
      AppModeColors.actionFill(cs.brightness);
  static Color _onChosenFill(ColorScheme cs) =>
      AppModeColors.onActionFill(cs.brightness);

  /// The calendar (U-20). Light keeps the framework's look; dark gets a chosen
  /// day and a today that can be seen on the card.
  static DatePickerThemeData datePickerTheme(ColorScheme cs) {
    if (cs.brightness != Brightness.dark) return const DatePickerThemeData();
    final fill = WidgetStateProperty.resolveWith<Color?>(
      (states) =>
          states.contains(WidgetState.selected) ? _chosenFill(cs) : null,
    );
    final day = WidgetStateProperty.resolveWith<Color?>(
      (states) =>
          states.contains(WidgetState.selected) ? _onChosenFill(cs) : null,
    );
    final today = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.selected)) return _onChosenFill(cs);
      if (states.contains(WidgetState.disabled)) return null;
      return cs.onSurface;
    });
    return DatePickerThemeData(
      dayBackgroundColor: fill,
      dayForegroundColor: day,
      todayBackgroundColor: fill,
      todayForegroundColor: today,
      yearBackgroundColor: fill,
      yearForegroundColor: day,
    );
  }

  /// The clock face (U-21): a white dial in a box that looks like every other
  /// dialog.
  static TimePickerThemeData timePickerTheme(ColorScheme cs) {
    final card = ModeColors.of(cs.brightness).surfaceCard;
    Color selected(Set<WidgetState> states, Color on, Color off) =>
        states.contains(WidgetState.selected) ? on : off;
    final dark = cs.brightness == Brightness.dark;
    final mark = _chosenFill(cs);
    final onMark = _onChosenFill(cs);
    final chosenBox = dark ? mark : cs.primaryContainer;
    final digits = AppTextStyles.statNumber;
    return TimePickerThemeData(
      backgroundColor: cs.surface,
      elevation: 12,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(AppDimensions.radiusDialog),
        ),
      ),
      helpTextStyle: AppTextStyles.dialogTitle.copyWith(color: cs.onSurface),
      dialBackgroundColor: card,
      dialHandColor: mark,
      dialTextColor: WidgetStateColor.resolveWith(
        (states) => selected(states, onMark, cs.onSurface),
      ),
      hourMinuteColor: WidgetStateColor.resolveWith(
        (states) => selected(states, chosenBox, Colors.transparent),
      ),
      hourMinuteTextColor: WidgetStateColor.resolveWith(
        (states) => selected(
          states,
          dark ? onMark : cs.onSurface,
          cs.onSurfaceVariant,
        ),
      ),
      hourMinuteShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(AppDimensions.radiusField),
        ),
      ),
      hourMinuteTextStyle: digits,
      timeSelectorSeparatorTextStyle: WidgetStatePropertyAll(digits),
      entryModeIconColor: cs.onSurface,
    );
  }
}
