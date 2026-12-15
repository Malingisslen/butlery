// lib/widgets/common/buttons/saffron_glyph_button.dart
//
// The saffron surface with an ink glyph that SaffronSquareButton and
// SaffronRoundButton share; they differ only in shape and size. The name a
// screen reader hears is the caller's, since the glyph says nothing.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class SaffronGlyphButton extends StatelessWidget {
  const SaffronGlyphButton({
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    required this.shape,
    required this.dimension,
    this.busy = false,
    super.key,
  });

  final IconData icon;
  final String semanticLabel;

  /// Null leaves the button inert.
  final VoidCallback? onPressed;
  final ShapeBorder shape;
  final double dimension;

  /// Whether the action it stands for is running: the button keeps its saffron
  /// surface and gets the plate line, never the disabled look.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: onPressed != null,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: dimension,
        child: SaffronPress(
          shape: shape,
          // Busy keeps the button focusable, so Enter must reach a no-op.
          onTap: busy ? PlateLineButton.ignore : onPressed,
          builder: (context, pressed) {
            final color = pressed
                ? AppModeColors.onActionPrimaryPressed(brightness)
                : AppModeColors.onActionPrimary(brightness);
            return Stack(
              fit: StackFit.expand,
              children: [
                Center(child: ButleryIcon(icon, color: color)),
                if (busy)
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 0,
                    child: ButtonPlateLine(color: color),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
