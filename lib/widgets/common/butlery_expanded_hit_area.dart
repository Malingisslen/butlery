// lib/widgets/common/butlery_expanded_hit_area.dart
//
// A control drawn small keeps the 48 dp touch target as hit area only, so the
// page can be spaced by what the eye sees.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// [child] at its own size that answers touches up to [reach] past each of
/// its edges.
///
/// Layout, paint and semantics are the child's. A touch in the margin is
/// delivered to the child as if it had landed on the nearest point of the
/// child's box.
///
/// Every ancestor between this widget and the box that holds the margin tests
/// the touch against its own bounds first. Put it directly in the roomy
/// parent (a [Column] with space around the child); inside a parent that is
/// exactly as big as the child the margin is never reached.
///
/// The margin takes part in hit testing like any other box, so a sibling
/// painted later wins where the two overlap: give stacked controls a [reach]
/// that stops at half the gap between them.
class ButleryExpandedHitArea extends SingleChildRenderObjectWidget {
  const ButleryExpandedHitArea({
    required Widget super.child,
    required this.reach,
    super.key,
  });

  final EdgeInsets reach;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderExpandedHitArea(reach: reach);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderExpandedHitArea renderObject,
  ) {
    renderObject.reach = reach;
  }
}

class RenderExpandedHitArea extends RenderProxyBox {
  RenderExpandedHitArea({required this.reach});

  EdgeInsets reach;

  // A box contains points up to but not including its far edge.
  static const double _edge = 0.01;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    final area = Rect.fromLTRB(
      -reach.left,
      -reach.top,
      size.width + reach.right,
      size.height + reach.bottom,
    );
    if (!area.contains(position)) return false;
    final inside = Offset(
      position.dx.clamp(0.0, math.max(0.0, size.width - _edge)),
      position.dy.clamp(0.0, math.max(0.0, size.height - _edge)),
    );
    return result.addWithRawTransform(
      transform: Matrix4.translationValues(
        inside.dx - position.dx,
        inside.dy - position.dy,
        0,
      ),
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }
}

/// [Semantics] whose node is at least [minSize] square, centred on the child,
/// while layout and paint stay the child's.
///
/// A control drawn small and given its touch margin by [ButleryExpandedHitArea]
/// reports that margin to assistive technology too; without it the semantics
/// rect is the drawn box and fails the 48 dp target. The rect may overlap its
/// neighbours.
class ButleryMinSizeSemantics extends SingleChildRenderObjectWidget {
  const ButleryMinSizeSemantics({
    required Widget super.child,
    this.label,
    this.selected,
    this.role,
    this.mergeDescendants = false,
    this.minSize = 48,
    super.key,
  });

  final String? label;
  final bool? selected;
  final SemanticsRole? role;

  /// True when the child already describes itself (a chip): its node is
  /// folded into this one, so the 48 dp rect carries the child's label and
  /// tap rather than sitting beside a smaller node that does.
  final bool mergeDescendants;
  final double minSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderMinSizeSemantics(
        properties: _properties,
        minSize: minSize,
        mergeDescendants: mergeDescendants,
        textDirection: Directionality.maybeOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMinSizeSemantics renderObject,
  ) {
    renderObject
      ..properties = _properties
      ..minSize = minSize
      ..mergeDescendants = mergeDescendants
      ..textDirection = Directionality.maybeOf(context);
  }

  SemanticsProperties get _properties => SemanticsProperties(
    label: label,
    button: true,
    selected: selected,
    role: role,
  );
}

class RenderMinSizeSemantics extends RenderSemanticsAnnotations {
  RenderMinSizeSemantics({
    required super.properties,
    required this.minSize,
    bool mergeDescendants = false,
    super.textDirection,
  }) : _mergeDescendants = mergeDescendants,
       super(container: true);

  double minSize;

  bool _mergeDescendants;
  bool get mergeDescendants => _mergeDescendants;
  set mergeDescendants(bool value) {
    if (_mergeDescendants == value) return;
    _mergeDescendants = value;
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (mergeDescendants) config.isMergingSemanticsOfDescendants = true;
  }

  @override
  Rect get semanticBounds => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: math.max(size.width, minSize),
    height: math.max(size.height, minSize),
  );
}
