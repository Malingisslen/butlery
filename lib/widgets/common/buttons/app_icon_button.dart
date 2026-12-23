// lib/widgets/common/buttons/app_icon_button.dart
//
// The icon-only button. Exported from action_buttons.dart so existing imports
// keep working.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/component_themes.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

/// Canonical icon-only button for the Butlery design system.
///
/// Enforces WCAG 4.1.2 by requiring [semanticLabel]. Wraps [IconButton] so
/// Material's 48dp minimum touch target (WCAG 2.5.5) is preserved.
/// Use this in place of raw [IconButton] for any icon-only action.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.color,
    this.iconSize,
    this.padding,
    this.filled = false,
    this.busy = false,
    this.outlinedOnInk = false,
    this.onPhoto = false,
    this.tintedSquare = false,
    this.quarterTurns = 0,
    super.key,
  });

  /// The icon to render.
  final IconData icon;

  /// Called when the button is tapped. Null disables the button.
  final VoidCallback? onPressed;

  /// Required screen-reader label (also used as tooltip).
  /// Must be provided from `AppLocalizations` — no hardcoded Swedish.
  final String semanticLabel;

  /// Icon tint. Defaults to the theme's icon theme color.
  final Color? color;

  /// Icon glyph size. Defaults to [IconButton]'s Material default (24).
  final double? iconSize;

  /// Padding inside the button; affects visual size but not the 48dp hit area.
  final EdgeInsetsGeometry? padding;

  /// An action-fill disc behind the glyph, for the one action of a row,
  /// such as the add button beside a text field.
  final bool filled;

  /// The action is under way: the plate line replaces the press response and
  /// taps are ignored, while the button keeps its name.
  final bool busy;

  /// A round paper-outlined button for a surface.ink band, the icon-only
  /// twin of `ActionButtonStyle.outlinedOnInk`. Takes its colours from the
  /// style, so [color] and [filled] do not apply.
  final bool outlinedOnInk;

  /// A round dark see-through button lying on a photo. Takes its colours from
  /// the style, as [outlinedOnInk] does.
  final bool onPhoto;

  /// A light green square, the twin of a filled search field.
  final bool tintedSquare;

  /// Turns the glyph, for a direction the icon set only draws one way.
  final int quarterTurns;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final own = tintedSquare
        ? ComponentThemes.tintedSquareIconButtonStyle(cs)
        : onPhoto
        ? ComponentThemes.onPhotoIconButtonStyle(cs)
        : outlinedOnInk
        ? ComponentThemes.outlinedOnInkIconButtonStyle(cs)
        : filled
        ? IconButton.styleFrom(
            backgroundColor: AppModeColors.actionFill(cs.brightness),
            foregroundColor: AppModeColors.onActionFill(cs.brightness),
          )
        : null;
    final style = busy
        ? PlateLineButton.busyStyle(
            own,
            Theme.of(context).iconButtonTheme.style,
            onFill: filled,
          )
        : own;
    // The name sits inside the button node as its label; IconButton's own
    // tooltip would name it through the tooltip field instead.
    //
    // The container gives Tooltip's OverlayPortal wrapper a render object of
    // its own to form its node. Without it the wrapper becomes a sibling-merge
    // node of the ancestor, and Flutter does not drop such a node's children
    // when they lie outside the viewport's semantics clip: off screen, below a
    // tall header, the button kept a node with an inverted rect.
    return Semantics(
      container: true,
      child: Tooltip(
        message: semanticLabel,
        excludeFromSemantics: true,
        child: BusyButtonSemantics(
          busy: busy,
          name: semanticLabel,
          child: IconButton(
            icon: Semantics(
              label: semanticLabel,
              child: quarterTurns == 0
                  ? ButleryIcon(icon, color: color, size: iconSize)
                  : RotatedBox(
                      quarterTurns: quarterTurns,
                      child: ButleryIcon(icon, color: color, size: iconSize),
                    ),
            ),
            onPressed: busy ? PlateLineButton.ignore : onPressed,
            style: style,
            padding: padding ?? const EdgeInsets.all(AppDimensions.space8),
          ),
        ),
      ),
    );
  }
}
