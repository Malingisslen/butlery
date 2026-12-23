import 'package:flutter/material.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_shadows.dart';

/// The field edge drawn [AppDimensions.controlVisualHeight] tall inside a
/// decorator that is laid out up to the 48 dp touch target (B-03), so the
/// semantics node and the hit area of a field are the full 48 while the box
/// reads 40.
///
/// With a [shadow] ink the box also casts the soft field shadow (U-16),
/// painted outside the box only.
class ButleryFieldBorder extends OutlineInputBorder {
  const ButleryFieldBorder({
    super.borderRadius,
    super.borderSide,
    this.shadow,
    this.cropped = true,
  });

  /// Null casts no shadow, as a disabled field.
  final Color? shadow;

  /// False where the box fills the whole decorator, as the composer field.
  final bool cropped;

  Rect _box(Rect rect) => cropped ? visualBox(rect) : rect;

  void _paintShadow(Canvas canvas, Rect box, TextDirection? textDirection) {
    final ink = shadow;
    if (ink == null) return;
    final rrect = borderRadius.resolve(textDirection).toRRect(box);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(box.inflate(_shadowReach))
          ..addRRect(rrect),
      );
    for (final l in AppShadows.cardLayers) {
      canvas.drawRRect(
        rrect.shift(Offset(l.dx, l.dy)).inflate(l.spread),
        BoxShadow(
          color: ink.withValues(alpha: l.alpha),
          blurRadius: l.blur,
        ).toPaint(),
      );
    }
    canvas.restore();
  }

  static const double _shadowReach = 16;

  /// [box] as drawn: a decorator no taller than the touch target loses the
  /// slack above and below the 40 dp box, a taller one (several lines) is
  /// drawn in full. The focus ring reads the same rule.
  static Rect visualBox(Rect box) {
    if (box.height > AppDimensions.minTouchTarget) return box;
    final inset = ((box.height - AppDimensions.controlVisualHeight) / 2).clamp(
      0.0,
      AppDimensions.fieldTapPad,
    );
    return Rect.fromLTRB(
      box.left,
      box.top + inset,
      box.right,
      box.bottom - inset,
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      super.getInnerPath(_box(rect), textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(_box(rect), textDirection: textDirection);

  // Flutter 3.44 fills the decorator through paintInterior with the full
  // rect, not getOuterPath, so the fill needs the same inset.
  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) {
    super.paintInterior(
      canvas,
      _box(rect),
      paint,
      textDirection: textDirection,
    );
  }

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    _paintShadow(canvas, _box(rect), textDirection);
    super.paint(
      canvas,
      _box(rect),
      gapStart: gapStart,
      gapExtent: gapExtent,
      gapPercentage: gapPercentage,
      textDirection: textDirection,
    );
  }

  @override
  ButleryFieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => ButleryFieldBorder(
    borderRadius: borderRadius ?? this.borderRadius,
    borderSide: borderSide ?? this.borderSide,
    shadow: shadow,
    cropped: cropped,
  );

  @override
  ButleryFieldBorder scale(double t) => ButleryFieldBorder(
    borderRadius: borderRadius * t,
    borderSide: borderSide.scale(t),
    shadow: shadow,
    cropped: cropped,
  );

  // OutlineInputBorder's own lerp hands back a plain OutlineInputBorder,
  // which would drop the inset for the rest of the animation.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    final result = super.lerpFrom(a, t);
    return a is ButleryFieldBorder && result is OutlineInputBorder
        ? ButleryFieldBorder(
            borderRadius: result.borderRadius,
            borderSide: result.borderSide,
            shadow: shadow,
            cropped: cropped,
          )
        : result;
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    final result = super.lerpTo(b, t);
    return b is ButleryFieldBorder && result is OutlineInputBorder
        ? ButleryFieldBorder(
            borderRadius: result.borderRadius,
            borderSide: result.borderSide,
            shadow: shadow,
            cropped: cropped,
          )
        : result;
  }
}
