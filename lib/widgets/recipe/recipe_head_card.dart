// lib/widgets/recipe/recipe_head_card.dart
//
// The one white card under the title: the allergen box on top and the waiting
// row below (R-61). Both decide for themselves whether they draw anything, so
// the card is painted only when its content has a height.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_shadows.dart';

class RecipeHeadCard extends StatelessWidget {
  const RecipeHeadCard({required this.children, super.key});

  final List<Widget> children;

  static const cardKey = ValueKey('recipe-head-card');

  @override
  Widget build(BuildContext context) {
    return _CardWhenFilled(
      key: cardKey,
      decoration: BoxDecoration(
        color: context.modeColors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        boxShadow: AppShadows.card(context),
      ),
      gap: AppDimensions.space8,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _CardWhenFilled extends SingleChildRenderObjectWidget {
  const _CardWhenFilled({
    required this.decoration,
    required this.gap,
    required super.child,
    super.key,
  });

  final BoxDecoration decoration;

  /// Space above and below a card that is drawn; none around an empty one.
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCardWhenFilled(decoration, gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCardWhenFilled renderObject,
  ) => renderObject
    ..decoration = decoration
    ..gap = gap;
}

class _RenderCardWhenFilled extends RenderShiftedBox {
  _RenderCardWhenFilled(this._decoration, this._gap) : super(null);

  BoxDecoration _decoration;
  BoxDecoration get decoration => _decoration;
  set decoration(BoxDecoration value) {
    if (value == _decoration) return;
    _decoration = value;
    _painter?.dispose();
    _painter = null;
    markNeedsPaint();
  }

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  BoxPainter? _painter;

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints.loosen(), parentUsesSize: true);
    final filled = child.size.height > 0;
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        filled ? child.size.height + 2 * _gap : 0,
      ),
    );
    (child.parentData! as BoxParentData).offset = Offset(0, filled ? _gap : 0);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child!;
    final at = offset + (child.parentData! as BoxParentData).offset;
    if (child.size.height > 0) {
      (_painter ??= _decoration.createBoxPainter(markNeedsPaint)).paint(
        context.canvas,
        at,
        ImageConfiguration(size: child.size),
      );
    }
    context.paintChild(child, at);
  }

  @override
  void detach() {
    _painter?.dispose();
    _painter = null;
    super.detach();
  }
}
