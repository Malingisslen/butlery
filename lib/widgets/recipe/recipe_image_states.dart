import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// A photo that exists but failed to load. Unlike a recipe with no photo,
/// which collapses its media area, this keeps the area so the layout does not
/// jump when the network wavers, and says why it is empty
class RecipeImageFailedPlate extends StatelessWidget {
  const RecipeImageFailedPlate({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = context.l10n.imageCouldNotBeShown;
    return Semantics(
      label: label,
      image: true,
      child: ExcludeSemantics(
        child: ColoredBox(
          color: cs.surfaceContainerHighest,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ButleryIcon(
                  ButleryIcons.image,
                  size: AppDimensions.iconSizeHero,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(height: AppDimensions.space8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
