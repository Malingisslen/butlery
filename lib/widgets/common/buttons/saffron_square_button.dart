// lib/widgets/common/buttons/saffron_square_button.dart
//
// The small saffron square with an ink plus that adds a row beside a field
// ("Lägg till vara"). One tap target of 48 dp; the
// name a screen reader hears is the caller's, since the glyph says nothing.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/saffron_glyph_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

class SaffronSquareButton extends StatelessWidget {
  const SaffronSquareButton({
    required this.semanticLabel,
    required this.onPressed,
    this.icon = ButleryIcons.plus,
    this.busy = false,
    this.busyLabel,
    super.key,
  });

  final String semanticLabel;

  /// Null leaves the button inert.
  final VoidCallback? onPressed;

  final IconData icon;

  /// Whether the add it stands for is running: the button keeps its saffron
  /// surface and gets the plate line, never the disabled look.
  final bool busy;

  /// What a screen reader hears while [busy], for example "Lägger till …".
  /// Null keeps [semanticLabel].
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final button = SaffronGlyphButton(
      icon: icon,
      semanticLabel: semanticLabel,
      onPressed: onPressed,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      dimension: AppDimensions.minTouchTarget,
      busy: busy,
    );
    return BusyButtonSemantics(
      busy: busy,
      name: semanticLabel,
      busyLabel: busyLabel,
      child: button,
    );
  }
}
