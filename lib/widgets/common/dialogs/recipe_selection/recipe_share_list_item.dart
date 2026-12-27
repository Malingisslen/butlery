import 'package:flutter/material.dart';

import 'package:butlery/widgets/recipe/recipe_row_facts.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

/// One recipe to tick in a picking dialog: tap the row or the box. A recipe
/// already shared with the receiver shows the success badge.
class RecipeShareListItem extends StatelessWidget {
  final Recipe recipe;
  final bool isSelected;
  final bool isAlreadyShared;
  final ValueChanged<bool> onSelectionChanged;

  const RecipeShareListItem({
    super.key,
    required this.recipe,
    required this.isSelected,
    this.isAlreadyShared = false,
    required this.onSelectionChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      // The card under the rows is the surface.
      tileColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space12,
      ),
      horizontalTitleGap: AppDimensions.space12,
      // The words come before the thumbnail where the row is tight.
      leading: dropsRowThumbnail(context)
          ? null
          : recipe.imageUrls.isNotEmpty
          ? NetworkImageWidget(
              imageUrl: recipe.imageUrls.first,
              width: AppDimensions.iconSizeXl,
              height: AppDimensions.iconSizeXl,
              fit: BoxFit.contain,
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
              errorWidget: _buildPlaceholder(context),
            )
          : _buildPlaceholder(context),
      title: WholeWordText(
        recipe.title,
        style: AppTextStyles.titleMedium,
        maxLines: 2,
      ),
      subtitle: _buildSubtitle(context),
      trailing: ButleryCheckbox(
        value: isSelected,
        onChanged: onSelectionChanged,
      ),
      onTap: () => onSelectionChanged(!isSelected),
    );
  }

  Widget _buildBadge(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: AppDimensions.space4,
      ),
      decoration: BoxDecoration(
        color: context.modeColors.surfaceTintSuccess,
        borderRadius: BorderRadius.zero,
      ),
      child: Text(
        context.l10n.dialogAlreadyShared,
        style: AppTextStyles.labelSmallSuccess.copyWith(
          color: context.modeColors.onSuccessContainer,
        ),
      ),
    );
  }

  Widget _buildSubtitle(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final successColor = context.modeColors.success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Beside the title it would leave the title no width.
        if (isAlreadyShared) _buildBadge(context),
        Text(
          recipe.mealType,
          style: isAlreadyShared
              ? AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurfaceVariant,
                )
              : AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurface,
                ),
        ),
        if (recipe.description.isNotEmpty)
          Text(
            recipe.description,
            style: isAlreadyShared
                ? AppTextStyles.labelMedium
                : AppTextStyles.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: AppDimensions.space4),
        RecipeRowFacts(
          minutes: recipe.timeMinutes,
          portions: recipe.portions,
          dotGap: AppDimensions.space8,
          style: AppTextStyles.bodySmall.copyWith(
            color: isAlreadyShared ? successColor : null,
            fontSize: AppTextStyles.labelSmall.fontSize,
          ),
          iconColor: isAlreadyShared ? successColor : cs.onSurfaceVariant,
        ),
      ],
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final successColor = context.modeColors.success;
    return Container(
      width: AppDimensions.iconSizeXl,
      height: AppDimensions.iconSizeXl,
      decoration: BoxDecoration(
        color: isAlreadyShared
            ? context.modeColors.surfaceTintSuccess
            : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: ButleryIcon(
        ButleryIcons.utensils,
        color: isAlreadyShared ? successColor : cs.onSurface,
        size: AppDimensions.iconSizeM,
      ),
    );
  }
}
