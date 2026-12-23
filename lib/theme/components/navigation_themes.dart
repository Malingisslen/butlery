/// Navigation and container theme configurations.
///
/// **UI Redesign:**
/// - Bottom Nav: Primary background
/// - Tab Bar: the saffron plate line under the selected word
/// - Dialogs/Sheets: the page colour, no edge

import 'package:flutter/material.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_colors_dark.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';

/// Navigation, app bar, dialog, and container component themes.
/// All methods accept [ColorScheme] for dark/light mode awareness.
class NavigationThemes {
  NavigationThemes._();

  /// App bar theme
  static AppBarTheme appBarTheme(ColorScheme cs) {
    return AppBarTheme(
      backgroundColor: cs.primary,
      foregroundColor: cs.onPrimary,
      elevation: 0,
      shadowColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: AppTextStyles.appBarTitle.copyWith(
        color: cs.onPrimary,
      ),
      iconTheme: IconThemeData(
        color: cs.onPrimary,
        size: AppDimensions.iconSizeL,
      ),
      actionsIconTheme: IconThemeData(
        color: cs.onPrimary,
        size: AppDimensions.iconSizeL,
      ),
    );
  }

  /// Bottom navigation bar theme
  static BottomNavigationBarThemeData bottomNavigationBarTheme(ColorScheme cs) {
    return BottomNavigationBarThemeData(
      backgroundColor: cs.primary,
      selectedItemColor: cs.onPrimary,
      unselectedItemColor: cs.onPrimary.withValues(alpha: 0.7),
      selectedLabelStyle: AppTextStyles.navLabel.copyWith(
        color: cs.onPrimary,
      ),
      unselectedLabelStyle: AppTextStyles.navLabel.copyWith(
        color: cs.onPrimary.withValues(alpha: 0.7),
      ),
      type: BottomNavigationBarType.fixed,
      elevation: 0,
    );
  }

  static const double tabPlateLineHeight = 3.0;

  static const double tabPlateLineOverhang = 5.0;

  /// Tab bar theme
  ///
  /// The selected tab carries the plate line under its word, saffron in both
  /// modes: token progressIndicator #D68523 (the drawing,
  /// has `background:#ce7c1e`). It used to be cs.primary,
  /// which is surface.ink in both schemes.
  ///
  /// A view that
  /// sets its own labelColor (friends_list_view.dart,
  /// group_shared_content_section.dart) still overrides this.
  static TabBarThemeData tabBarTheme(ColorScheme cs) {
    final plateLine = cs.brightness == Brightness.dark
        ? AppColorsDark.progressIndicator
        : AppColors.progressIndicator;
    return TabBarThemeData(
      labelColor: cs.onSurface,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: AppTextStyles.tabText.copyWith(
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelStyle: AppTextStyles.labelMedium,
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: plateLine, width: tabPlateLineHeight),
        borderRadius: const BorderRadius.all(
          Radius.circular(AppDimensions.radiusKnob),
        ),
        insets: const EdgeInsets.symmetric(
          horizontal: -tabPlateLineOverhang,
        ),
      ),
      indicatorSize: TabBarIndicatorSize.label,
    );
  }

  /// The surface of a layer over the page, a dialog or a sheet: the page's
  /// own colour in both modes (Malin 2026-12-23, small views follow the large
  /// ones), so the white cards and fields inside read as they do on a page.
  /// The scrim and the shadow separate the layer from what is under it.
  static Color _layerSurface(ColorScheme cs) => cs.surface;

  static Color _layerShadow(ColorScheme cs) =>
      (cs.brightness == Brightness.dark ? Colors.black : AppColors.forestGreen)
          .withValues(alpha: _layerShadowAlpha);

  static const double _layerShadowAlpha = 0.3;
  static const double _layerElevation = 12;

  /// Dialog theme: no edge, radius 18, a soft shadow (U-12). Dialogs must NOT
  /// hand-override shape/background (BUT-1237): the theme is the single
  /// source.
  static DialogThemeData dialogTheme(ColorScheme cs) {
    return DialogThemeData(
      backgroundColor: _layerSurface(cs),
      barrierColor: cs.scrim,
      elevation: _layerElevation,
      shadowColor: _layerShadow(cs),
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(AppDimensions.radiusDialog),
        ),
      ),
      titleTextStyle: AppTextStyles.dialogTitle.copyWith(
        color: cs.onSurface,
      ),
      contentTextStyle: AppTextStyles.bodyMedium.copyWith(
        color: cs.onSurface,
      ),
    );
  }

  /// Bottom sheet theme: no edge, top radius 22, a soft shadow (U-13).
  static BottomSheetThemeData bottomSheetTheme(ColorScheme cs) {
    return BottomSheetThemeData(
      backgroundColor: _layerSurface(cs),
      elevation: _layerElevation,
      surfaceTintColor: Colors.transparent,
      shadowColor: _layerShadow(cs),
      // The bottom edge meets the screen edge and stays sharp.
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusSheet),
        ),
      ),
      modalBackgroundColor: _layerSurface(cs),
      modalElevation: _layerElevation,
      modalBarrierColor: cs.scrim,
      // On a wide screen every sheet keeps one column.
      constraints: const BoxConstraints(
        maxWidth: AppDimensions.dialogMaxWidthLarge,
      ),
      // The handle is 44 × 4 in border-control. Only
      // showButlerySheet turns it on.
      dragHandleColor: cs.outline,
      dragHandleSize: const Size(44, 4),
    );
  }
}
