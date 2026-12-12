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
    this.edgeColor,
    this.edgeWidth = 1.5,
    this.padding,
    this.clipBehavior = Clip.none,
    this.child,
  });

  final Color? edgeColor;
  final double edgeWidth;
  final EdgeInsetsGeometry? padding;
  final Clip clipBehavior;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return ButleryOutlinedBox(
      color: context.modeColors.surfaceCard,
      borderColor: edgeColor,
      borderWidth: edgeWidth,
      radius: AppDimensions.radiusCard,
      boxShadow: AppShadows.card(context),
      padding: padding,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}
