import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// The owner's way in to what waits on a recipe. The row only counts and
/// points; the suggestion notice, the share-request banner and the comments
/// stay where they are.
class RecipeWaitingRow extends StatelessWidget {
  const RecipeWaitingRow({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  static const rowKey = ValueKey('recipeWaiting.row');

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final brightness = Theme.of(context).brightness;
    final l = context.l10n;
    return Padding(
      key: rowKey,
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: Semantics(
        label: l.a11yRecipeWaitingRowOpen,
        button: true,
        child: Material(
          color: context.modeColors.surfaceTintWarning,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          ),
          clipBehavior: Clip.antiAlias,
          child: PressFill(
            surface: PressSurface.raised,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space12,
                    vertical: AppDimensions.space8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.recipeWaitingRow(count),
                          style: AppTextStyles.captionBase.copyWith(
                            color: AppModeColors.textBody(brightness),
                          ),
                        ),
                      ),
                      ButleryIcon(
                        ButleryIcons.arrowRight,
                        color: AppModeColors.textBody(brightness),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
