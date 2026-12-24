/// Component theme system - barrel export for all component themes.

export 'components/button_themes.dart';
export 'components/input_themes.dart';
export 'components/navigation_themes.dart';
export 'components/feedback_themes.dart';
export 'components/overlay_themes.dart';

import 'package:flutter/material.dart';
import 'package:butlery/theme/components/button_themes.dart';
import 'package:butlery/theme/components/input_themes.dart';
import 'package:butlery/theme/components/navigation_themes.dart';
import 'package:butlery/theme/components/feedback_themes.dart';
import 'package:butlery/theme/components/overlay_themes.dart';

/// Legacy facade maintaining existing API for backward compatibility.
/// All methods now accept [ColorScheme] for dark/light mode awareness.
class ComponentThemes {
  ComponentThemes._();

  // Buttons
  static ElevatedButtonThemeData elevatedButtonTheme(ColorScheme cs) =>
      ButtonThemes.elevatedButtonTheme(cs);
  static FilledButtonThemeData filledButtonTheme(ColorScheme cs) =>
      ButtonThemes.filledButtonTheme(cs);
  static OutlinedButtonThemeData outlinedButtonTheme(ColorScheme cs) =>
      ButtonThemes.outlinedButtonTheme(cs);
  static TextButtonThemeData textButtonTheme(ColorScheme cs) =>
      ButtonThemes.textButtonTheme(cs);
  static IconButtonThemeData iconButtonTheme(ColorScheme cs) =>
      ButtonThemes.iconButtonTheme(cs);
  static FloatingActionButtonThemeData floatingActionButtonTheme(
    ColorScheme cs,
  ) => ButtonThemes.floatingActionButtonTheme(cs);

  // Inputs
  static InputDecorationTheme inputDecorationTheme(ColorScheme cs) =>
      InputThemes.inputDecorationTheme(cs);
  static CardThemeData cardTheme(ColorScheme cs) => InputThemes.cardTheme(cs);
  static ListTileThemeData listTileTheme(ColorScheme cs) =>
      InputThemes.listTileTheme(cs);

  /// The chip with its locked geometry (P5-U34): 13 px across and 7 px
  /// down inside a 1 px edge, and a pill (tokens.json controls.chip,
  /// :824-832,
  /// `padding:7px 13px`). That makes the visible chip 34 px high, as drawn
  /// ("Synlig 80 × 34"), inside the 48 dp hit area.
  ///
  /// The 13 px is split into 7 px chip padding and 6 px label padding on
  /// each side. A plain chip then has 13 px before and after its label; a
  /// selected chip's 18 dp check box is followed by the 6 px gap, which puts
  /// the label where the drawing's 12 px check and 6 px gap do. An avatar
  /// or a delete icon gets the same 6 px gap to the label, so no label
  /// touches its icon (interpretation: the drawing shows only the check).
  static ChipThemeData chipTheme(ColorScheme cs) =>
      InputThemes.chipTheme(cs).copyWith(
        padding: chipPadding,
        labelPadding: chipLabelPadding,
      );

  /// tokens.json controls.chip paddingY 7, and 7 of paddingX 13.
  static const EdgeInsets chipPadding = EdgeInsets.symmetric(
    horizontal: 7,
    vertical: 7,
  );

  /// The other 6 of paddingX 13; also the gap between check, avatar or
  /// delete icon and the label (`gap:6px` between check and label).
  static const EdgeInsetsDirectional chipLabelPadding =
      EdgeInsetsDirectional.symmetric(horizontal: 6);

  // Navigation
  static AppBarTheme appBarTheme(ColorScheme cs) =>
      NavigationThemes.appBarTheme(cs);
  static BottomNavigationBarThemeData bottomNavigationBarTheme(
    ColorScheme cs,
  ) => NavigationThemes.bottomNavigationBarTheme(cs);
  static TabBarThemeData tabBarTheme(ColorScheme cs) =>
      NavigationThemes.tabBarTheme(cs);
  static DialogThemeData dialogTheme(ColorScheme cs) =>
      NavigationThemes.dialogTheme(cs);
  static BottomSheetThemeData bottomSheetTheme(ColorScheme cs) =>
      NavigationThemes.bottomSheetTheme(cs);

  // Feedback
  static SnackBarThemeData snackBarTheme(ColorScheme cs) =>
      FeedbackThemes.snackBarTheme(cs);
  static DividerThemeData dividerTheme(ColorScheme cs) =>
      FeedbackThemes.dividerTheme(cs);
  static SwitchThemeData switchTheme(ColorScheme cs) =>
      FeedbackThemes.switchTheme(cs);
  static CheckboxThemeData checkboxTheme(ColorScheme cs) =>
      FeedbackThemes.checkboxTheme(cs);
  static RadioThemeData radioTheme(ColorScheme cs) =>
      FeedbackThemes.radioTheme(cs);
  static SliderThemeData sliderTheme(ColorScheme cs) =>
      FeedbackThemes.sliderTheme(cs);
  static ProgressIndicatorThemeData progressIndicatorTheme(ColorScheme cs) =>
      FeedbackThemes.progressIndicatorTheme(cs);
  static ScrollbarThemeData scrollbarTheme(ColorScheme cs) =>
      FeedbackThemes.scrollbarTheme(cs);

  // Overlays
  static TextSelectionThemeData textSelectionTheme(ColorScheme cs) =>
      OverlayThemes.textSelectionTheme(cs);
  static TooltipThemeData tooltipTheme(ColorScheme cs) =>
      OverlayThemes.tooltipTheme(cs);
  static PopupMenuThemeData popupMenuTheme(ColorScheme cs) =>
      OverlayThemes.popupMenuTheme(cs);
  static DatePickerThemeData datePickerTheme(ColorScheme cs) =>
      OverlayThemes.datePickerTheme(cs);
  static TimePickerThemeData timePickerTheme(ColorScheme cs) =>
      OverlayThemes.timePickerTheme(cs);

  // Named styles (accept ColorScheme)
  static ButtonStyle primaryButtonStyle(ColorScheme cs) =>
      ButtonThemes.primaryButtonStyle(cs);
  static ButtonStyle heroButtonStyle(ColorScheme cs) =>
      ButtonThemes.heroButtonStyle(cs);
  static ButtonStyle textButtonStyle(ColorScheme cs) =>
      ButtonThemes.textButtonStyle(cs);
  static ButtonStyle secondaryButtonStyle(ColorScheme cs) =>
      ButtonThemes.secondaryButtonStyle(cs);
  static ButtonStyle dangerButtonStyle(ColorScheme cs) =>
      ButtonThemes.dangerButtonStyle(cs);
  static ButtonStyle outlinedButtonStyle(ColorScheme cs) =>
      ButtonThemes.outlinedButtonStyleNamed(cs);
  static ButtonStyle onInkButtonStyle(ColorScheme cs) =>
      ButtonThemes.onInkButtonStyle(cs);
  static ButtonStyle outlinedOnInkButtonStyle(ColorScheme cs) =>
      ButtonThemes.outlinedOnInkButtonStyle(cs);
  static ButtonStyle outlinedOnInkIconButtonStyle(ColorScheme cs) =>
      ButtonThemes.outlinedOnInkIconButtonStyle(cs);
  static ButtonStyle onPhotoButtonStyle(ColorScheme cs) =>
      ButtonThemes.onPhotoButtonStyle(cs);
  static ButtonStyle onPhotoIconButtonStyle(ColorScheme cs) =>
      ButtonThemes.onPhotoIconButtonStyle(cs);
  static ButtonStyle tintedSquareIconButtonStyle(ColorScheme cs) =>
      ButtonThemes.tintedSquareIconButtonStyle(cs);
  static ButtonStyle extendedFabStyle(ColorScheme cs) =>
      ButtonThemes.extendedFabStyle(cs);
}
