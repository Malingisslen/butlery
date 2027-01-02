import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/recipe/recipe_initial_plate.dart';

class RecipeShelf extends StatelessWidget {
  /// Null when the shelf sits under tabs that already name it.
  final String? title;
  final List<Recipe> recipes;
  final void Function(Recipe) onRecipeTap;

  const RecipeShelf({
    super.key,
    this.title,
    required this.recipes,
    required this.onRecipeTap,
  });

  static const int _titleLines = 2;

  /// How much taller the card's title lines get at the user's text size.
  static double _titleGrowth(BuildContext context) {
    final style = AppTextStyles.labelSmall;
    final base = style.fontSize ?? 12;
    final scaled = MediaQuery.textScalerOf(context).scale(base);
    return (scaled - base) * (style.height ?? 1.0) * _titleLines;
  }

  @override
  Widget build(BuildContext context) {
    if (recipes.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            child: SectionHeading(title!),
          ),
        const SizedBox(height: AppDimensions.space12),
        SizedBox(
          // The card title takes two lines and grows with the text size.
          height:
              AppDimensions.thumbnailLargeSize +
              AppDimensions.space8 +
              _titleGrowth(context),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space12,
            ),
            itemCount: recipes.length,
            itemBuilder: (context, index) {
              final recipe = recipes[index];
              return _ShelfCard(
                recipe: recipe,
                onTap: () => onRecipeTap(recipe),
              );
            },
          ),
        ),
        const SizedBox(height: AppDimensions.space12),
      ],
    );
  }
}

class _ShelfCard extends StatelessWidget {
  final Recipe recipe;
  final VoidCallback onTap;

  const _ShelfCard({required this.recipe, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final thumbnail = recipe.displayThumbnailUrl;

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppDimensions.space12),
      child: ButleryTapTarget(
        semanticLabel: context.l10n.a11yShelfRecipeOpen,
        onTap: onTap,
        child: SizedBox(
          width: AppDimensions.thumbnailLargeSize,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: AppDimensions.thumbnailLargeSize,
                height: AppDimensions.imageSizeThumbnail,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: RecipeInitialPlate.onCard(context),
                  borderRadius: BorderRadius.circular(
                    AppDimensions.radiusCard,
                  ),
                ),
                child: thumbnail != null
                    ? SimpleImageWidget(
                        imageUrl: thumbnail,
                        fit: BoxFit.cover,
                        config: ImageConfig.thumbnail(),
                      )
                    : RecipeInitialPlate(
                        title: recipe.title,
                        color: RecipeInitialPlate.onCard(context),
                        letterSize: AppDimensions.imageSizeThumbnail * 0.35,
                      ),
              ),
              const SizedBox(height: AppDimensions.space4),
              Text(
                recipe.title,
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
