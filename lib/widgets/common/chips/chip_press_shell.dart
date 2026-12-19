// lib/widgets/common/chips/chip_press_shell.dart
//
// The press animation every chip shares. The chip's own PressFill stays at the
// chip call, because press_fill_chip_test reads a chip sitting directly inside
// one.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/buttons/animated_pressable.dart';

class ChipPressShell extends StatelessWidget {
  const ChipPressShell({required this.enabled, required this.child, super.key});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedPressable(
      enableHapticFeedback: false,
      enabled: enabled,
      child: child,
    );
  }
}
