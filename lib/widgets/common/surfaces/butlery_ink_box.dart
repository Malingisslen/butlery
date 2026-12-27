// lib/widgets/common/surfaces/butlery_ink_box.dart

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// The box of a button on the ink ground: rounded, with the thin on-ink edge.
/// A filled state that needs no edge sets [outlined] to false.
class ButleryInkBox extends StatelessWidget {
  const ButleryInkBox({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.constraints,
    this.padding,
    this.color,
    this.outlined = true,
  });

  final Widget child;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final bool outlined;

  @override
  Widget build(BuildContext context) => ButleryOutlinedBox(
    width: width,
    height: height,
    constraints: constraints,
    padding: padding,
    alignment: Alignment.center,
    color: color,
    borderColor: outlined ? AppModeColors.borderOnInk() : null,
    radius: AppDimensions.radiusControl,
    child: child,
  );
}
