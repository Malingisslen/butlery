/// Predefined shadow patterns for consistent elevation across the app.
///
/// Usage:
/// ```dart
/// Container(
///   decoration: BoxDecoration(
///     boxShadow: AppShadows.card,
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
  /// elements, drawn in the ink green rather than black.
  static const Color _ink = AppColors.forestGreen;

  /// Subtle shadow for minimal elevation (hover states, badges)
  static List<BoxShadow> get subtle => card;

  /// Standard card shadow (most common)
  static List<BoxShadow> get card => [
    BoxShadow(
      color: _ink.withValues(alpha: 0.14),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: _ink.withValues(alpha: 0.12),
      blurRadius: 6,
      spreadRadius: -2,
      offset: const Offset(0, 3),
    ),
  ];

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

  /// Lifted card shadow: the same single card shadow.
  static List<BoxShadow> get cardLifted => card;

  /// Active chip glow — green-tinted shadow for selected filter chips
  static List<BoxShadow> activeChip(Color primaryColor) => [
    BoxShadow(
      color: primaryColor.withValues(alpha: 0.4),
      blurRadius: 12,
      offset: const Offset(0, 2),
    ),
  ];
}
