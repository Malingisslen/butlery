// lib/widgets/common/buttons/butlery_cart_fab.dart
//
// The round shopping-cart button of the week menu: always in the same corner,
// one tap target of 48 dp. The kit's `.b-fab`. The name a screen reader hears
// is the caller's, since the glyph says nothing.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// What the small mark at the cart's top right says about the week.
enum CartMark {
  /// An empty week: nothing to send.
  none,

  /// The week has dishes that were never sent to a list.
  plus,

  /// The week is on a list.
  check,
}

class ButleryCartFab extends StatelessWidget {
  const ButleryCartFab({
    required this.semanticLabel,
    required this.onPressed,
    this.mark = CartMark.none,
    this.square = false,
    super.key,
  });

  final String semanticLabel;

  /// Null draws the disabled look and leaves the button inert.
  final VoidCallback? onPressed;

  final CartMark mark;

  /// The recipe page's footer shape (R-56): a rounded box 46 high with the
  /// plus drawn in the cart, not as a badge on its corner.
  final bool square;

  static const double _markSize = 20;
  static const Size _squareSize = Size(56, 46);

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final enabled = onPressed != null;
    final fill = enabled
        ? AppModeColors.actionFill(brightness)
        : AppModeColors.surfaceDisabled(brightness);
    final onFill = enabled
        ? AppModeColors.onActionFill(brightness)
        : Theme.of(context).colorScheme.onSurface;
    final Widget? marked = mark == CartMark.none || !enabled
        ? null
        : ButleryIcon(
            mark == CartMark.plus ? ButleryIcons.plus : ButleryIcons.check,
            size: AppDimensions.iconSizeXs,
            color: square ? onFill : AppModeColors.onActionPrimary(brightness),
          );
    if (square) {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      );
      return Semantics(
        label: semanticLabel,
        button: true,
        enabled: enabled,
        onTap: onPressed,
        excludeSemantics: true,
        child: SizedBox(
          width: _squareSize.width,
          height: AppDimensions.minTouchTarget,
          child: Center(
            child: SizedBox.fromSize(
              size: _squareSize,
              child: Material(
                color: fill,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: PressFill(
                  surface: PressSurface.ink,
                  child: InkWell(
                    onTap: onPressed,
                    customBorder: shape,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        ButleryIcon(ButleryIcons.shoppingCart, color: onFill),
                        if (marked != null)
                          // Inside the basket of the cart glyph.
                          Transform.translate(
                            offset: const Offset(1, -3),
                            child: marked,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: enabled,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: AppDimensions.minTouchTarget,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: fill,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: PressFill(
                surface: PressSurface.ink,
                child: InkWell(
                  onTap: onPressed,
                  customBorder: const CircleBorder(),
                  child: Center(
                    child: ButleryIcon(
                      ButleryIcons.shoppingCart,
                      color: onFill,
                    ),
                  ),
                ),
              ),
            ),
            if (mark != CartMark.none && enabled)
              PositionedDirectional(
                top: -4,
                end: -4,
                child: IgnorePointer(
                  child: Container(
                    width: _markSize,
                    height: _markSize,
                    decoration: BoxDecoration(
                      color: AppModeColors.actionPrimary(brightness),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: marked,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
