// lib/widgets/common/surfaces/butlery_card_surface.dart

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// The white card on paper: `surface.card` with the shared card shadow.
/// [edgeColor] draws the one edge a card may carry, such as the active step.
class ButleryCardSurface extends StatelessWidget {
  const ButleryCardSurface({
    super.key,
    this.color,
    this.edgeColor,
    this.edgeWidth = 1.5,
    this.padding,
    this.clipBehavior = Clip.none,
    this.child,
  });

  /// Replaces `surface.card`, such as the surface of a chosen card.
  final Color? color;
  final Color? edgeColor;
  final double edgeWidth;
  final EdgeInsetsGeometry? padding;
  final Clip clipBehavior;
  final Widget? child;

  /// The card at rest as a value, for a card that paints its own decoration.
  static BoxDecoration decorationOf(BuildContext context) =>
      ButleryOutlinedBox.decoration(
        color: context.modeColors.surfaceCard,
        radius: AppDimensions.radiusCard,
        boxShadow: AppShadows.card(context),
      );

  @override
  Widget build(BuildContext context) {
    final rest = decorationOf(context);
    return ButleryOutlinedBox(
      color: color ?? rest.color,
      borderColor: edgeColor,
      borderWidth: edgeWidth,
      radius: AppDimensions.radiusCard,
      boxShadow: rest.boxShadow,
      padding: padding,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}
