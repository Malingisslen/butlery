// lib/widgets/common/buttons/saffron_round_button.dart
//
// The saffron circle with an ink glyph that is a page's one action and sits on
// the edge of the profile band ("Skicka meddelande" on a friend's profile).
// The name a screen reader hears is the caller's, since the glyph says nothing.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/buttons/saffron_glyph_button.dart';

class SaffronRoundButton extends StatelessWidget {
  const SaffronRoundButton({
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.busy = false,
    super.key,
  });

  static const double diameter = 56;

  final IconData icon;
  final String semanticLabel;

  /// Null leaves the button inert.
  final VoidCallback? onPressed;

  /// Whether the action it stands for is running: the button keeps its saffron
  /// surface and gets the plate line, never the disabled look.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SaffronGlyphButton(
      icon: icon,
      semanticLabel: semanticLabel,
      onPressed: onPressed,
      shape: const CircleBorder(),
      dimension: diameter,
      busy: busy,
    );
  }
}
