/// Minus and plus as the recipe page's portion selector draws them: white
/// buttons on a light green box, 48 dp targets (U-23). In dark mode the white
/// card and the box are the same colour, so the buttons take the page colour.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// The box around [value] and its two buttons.
class BoxedStepper extends StatelessWidget {
  const BoxedStepper({
    required this.value,
    required this.fewerLabel,
    required this.moreLabel,
    required this.onFewer,
    required this.onMore,
    this.fewerKey,
    this.moreKey,
    this.edgeColor,
    super.key,
  });

  /// What stands between the buttons, usually the number.
  final Widget value;
  final String fewerLabel;
  final String moreLabel;

  /// Null draws the button disabled.
  final VoidCallback? onFewer;
  final VoidCallback? onMore;
  final Key? fewerKey;
  final Key? moreKey;

  /// A form field's warning or error edge around the box.
  final Color? edgeColor;

  @override
  Widget build(BuildContext context) {
    final edge = edgeColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: edge == null ? null : Border.all(color: edge),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepperButton(
            key: fewerKey,
            icon: ButleryIcons.minus,
            label: fewerLabel,
            onPressed: onFewer,
          ),
          // Large text may leave the box no room for the value on one line.
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space12,
              ),
              child: value,
            ),
          ),
          _StepperButton(
            key: moreKey,
            icon: ButleryIcons.plus,
            label: moreLabel,
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = onPressed != null;
    final radius = BorderRadius.circular(AppDimensions.radiusControl);
    return Semantics(
      label: label,
      button: true,
      enabled: on,
      excludeSemantics: true,
      onTap: onPressed,
      child: ButleryControlFocus(
        child: Material(
          type: MaterialType.transparency,
          child: PressFill(
            surface: PressSurface.raised,
            child: InkWell(
              onTap: onPressed,
              borderRadius: radius,
              child: SizedBox.square(
                dimension: AppDimensions.minTouchTarget,
                child: Center(
                  child: Ink(
                    width: AppDimensions.minTouchTarget - AppDimensions.space8,
                    height: AppDimensions.minTouchTarget - AppDimensions.space8,
                    decoration: BoxDecoration(
                      color: cs.brightness == Brightness.dark
                          ? cs.surface
                          : context.modeColors.surfaceCard,
                      borderRadius: radius,
                    ),
                    child: Center(
                      child: ButleryIcon(
                        icon,
                        size: AppDimensions.iconSizeM,
                        color: on ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
