import 'package:flutter/material.dart';
import 'package:butlery/theme/app_dimensions.dart';

/// Consolidated layout container widgets.

/// Bottom action bar with top border and safe area.
class BottomActionContainer extends StatelessWidget {
  final Widget child;
  final Color? backgroundColor;
  final Color? borderColor;
  final EdgeInsets? padding;

  const BottomActionContainer({
    super.key,
    required this.child,
    this.backgroundColor,
    this.borderColor,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding ?? const EdgeInsets.all(AppDimensions.space16),
      decoration: BoxDecoration(
        color: backgroundColor ?? Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: borderColor ?? Theme.of(context).colorScheme.outlineVariant,
            width: AppDimensions.borderWidthStandard,
          ),
        ),
      ),
      child: SafeArea(child: child),
    );
  }
}
