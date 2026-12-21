import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// The full-width row that stands where a recipe's photo would sit, for a
/// recipe that has none. The caller shows it only to someone who may add a
/// photo, and drops it as soon as the recipe has an image.
class RecipeAddPhotoRow extends StatelessWidget {
  const RecipeAddPhotoRow({required this.onPressed, super.key});

  final VoidCallback onPressed;

  static const rowKey = ValueKey('test-recipe-add-photo-row');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = context.l10n.recipeAddPhoto;
    final radius = BorderRadius.circular(AppDimensions.radiusCard);
    return ButleryTapTarget(
      key: rowKey,
      semanticLabel: label,
      onTap: onPressed,
      borderRadius: radius,
      child: SizedBox(
        width: double.infinity,
        child: ButleryOutlinedBox(
          color: cs.surfaceContainerHighest,
          borderColor: cs.outlineVariant,
          borderRadius: radius,
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
            vertical: AppDimensions.space12,
          ),
          // The row's own label names the action; the visible words must not
          // be read a second time.
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ButleryIcon(
                  ButleryIcons.camera,
                  size: AppDimensions.iconSizeM,
                  color: cs.onSurface,
                ),
                const SizedBox(width: AppDimensions.space8),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyLarge.copyWith(
                      color: cs.onSurface,
                    ),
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
