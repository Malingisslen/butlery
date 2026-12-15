/// Predefined shadow patterns for consistent elevation across the app.
///
/// Usage:
/// ```dart
/// Container(
///   decoration: BoxDecoration(
///     boxShadow: AppShadows.card(context),
///   ),
/// )
/// ```

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_colors.dart';

/// Central repository for shadow definitions.
/// Ensures consistent elevation patterns across the entire app.
abstract class AppShadows {
  AppShadows._();

  /// Malin's "Svagare" (2026-12-08): one shadow for cards, buttons and raised
  /// elements, drawn in the ink green on light surfaces and in black on dark.
  static List<BoxShadow> card(BuildContext context) {
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.black
        : AppColors.forestGreen;
    return [
      BoxShadow(
        color: ink.withValues(alpha: 0.14),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
      BoxShadow(
        color: ink.withValues(alpha: 0.12),
        blurRadius: 6,
        spreadRadius: -2,
        offset: const Offset(0, 3),
      ),
    ];
  }

  /// Minimal elevation: the same single card shadow.
  static List<BoxShadow> subtle(BuildContext context) => card(context);

  /// Elevated shadow for dialogs and modals
  /// Equivalent to Material elevation ~4dp
  static List<BoxShadow> get elevated => [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.06),
      blurRadius: 12,
      offset: const Offset(0, 2),
    ),
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.12),
      blurRadius: 6,
      offset: const Offset(0, 4),
    ),
  ];

  /// Floating shadow for FABs and floating elements
  /// Equivalent to Material elevation ~8dp
  static List<BoxShadow> get floating => [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.08),
      blurRadius: 20,
      offset: const Offset(0, 4),
    ),
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.16),
      blurRadius: 10,
      offset: const Offset(0, 8),
    ),
  ];

  /// Active chip glow — green-tinted shadow for selected filter chips
  static List<BoxShadow> activeChip(Color primaryColor) => [
    BoxShadow(
      color: primaryColor.withValues(alpha: 0.4),
      blurRadius: 12,
      offset: const Offset(0, 2),
    ),
  ];
}
