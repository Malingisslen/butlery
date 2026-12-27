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

/// One layer of a layered shadow, in the units of tokens.json `shadows`.
class ShadowLayer {
  const ShadowLayer({
    required this.alpha,
    required this.blur,
    required this.dx,
    required this.dy,
    required this.spread,
  });

  final double alpha;
  final double blur;
  final double dx;
  final double dy;
  final double spread;
}

/// Central repository for shadow definitions.
/// Ensures consistent elevation patterns across the entire app.
abstract class AppShadows {
  AppShadows._();

  // Geometry pinned against design/tokens.json `shadows` by
  // design_tokens_drift_test.
  static const List<ShadowLayer> cardLayers = [
    ShadowLayer(alpha: 0.14, blur: 2, dx: 0, dy: 1, spread: 0),
    ShadowLayer(alpha: 0.12, blur: 6, dx: 0, dy: 3, spread: -2),
  ];
  static const List<ShadowLayer> elevatedLayers = [
    ShadowLayer(alpha: 0.06, blur: 12, dx: 0, dy: 2, spread: 0),
    ShadowLayer(alpha: 0.12, blur: 6, dx: 0, dy: 4, spread: 0),
  ];
  static const List<ShadowLayer> floatingLayers = [
    ShadowLayer(alpha: 0.08, blur: 20, dx: 0, dy: 4, spread: 0),
    ShadowLayer(alpha: 0.16, blur: 10, dx: 0, dy: 8, spread: 0),
  ];

  static List<BoxShadow> _paint(List<ShadowLayer> layers, Color ink) => [
    for (final l in layers)
      BoxShadow(
        color: ink.withValues(alpha: l.alpha),
        blurRadius: l.blur,
        spreadRadius: l.spread,
        offset: Offset(l.dx, l.dy),
      ),
  ];

  /// HM-16: a photo is left as it is down to 30 % of the height and then
  /// darkens to 86 % black, so paper text on its lower part stays readable.
  static const LinearGradient photoFade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.3, 1],
    colors: [Color(0x00000000), Color(0xDB000000)],
  );

  /// [photoFade] for a card whose text reaches high up, as with the party row
  /// under the name.
  static const LinearGradient photoFadeRaised = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0, 0.3, 1],
    colors: [Color(0x00000000), Color(0x99000000), Color(0xDB000000)],
  );

  /// Under small text lying on a photo of unknown brightness.
  static const List<Shadow> onPhotoText = [
    Shadow(color: Color(0x99000000), blurRadius: 6),
  ];

  /// Malin's "Svagare" (2026-12-08): one shadow for cards, buttons and raised
  /// elements, drawn in the ink green on light surfaces and in black on dark.
  static List<BoxShadow> card(BuildContext context) {
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.black
        : AppColors.forestGreen;
    return _paint(cardLayers, ink);
  }

  /// Minimal elevation: the same single card shadow.
  static List<BoxShadow> subtle(BuildContext context) => card(context);

  /// Elevated shadow for dialogs and modals
  /// Equivalent to Material elevation ~4dp
  static List<BoxShadow> get elevated => _paint(elevatedLayers, Colors.black);

  /// Floating shadow for FABs and floating elements
  /// Equivalent to Material elevation ~8dp
  static List<BoxShadow> get floating => _paint(floatingLayers, Colors.black);

  /// Active chip glow — green-tinted shadow for selected filter chips
  static List<BoxShadow> activeChip(Color primaryColor) => [
    BoxShadow(
      color: primaryColor.withValues(alpha: 0.4),
      blurRadius: 12,
      offset: const Offset(0, 2),
    ),
  ];
}
