// lib/widgets/recipe/recipe_row_card.dart
//
// The white card around one folded row at the foot of the recipe page (R-54).
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

class RecipeRowCard extends StatelessWidget {
  const RecipeRowCard({
    required this.child,
    this.margin = EdgeInsets.zero,
    super.key,
  });

  final Widget child;

  /// The page's side inset, for a caller that is not already inset.
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin.add(
        const EdgeInsets.symmetric(vertical: AppDimensions.space4),
      ),
      child: ButleryCardSurface(
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space4,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
