// lib/views/recipe_detail/recipe_related_recipes_section.dart
//
// BUT-1057: "Relaterade recept" and "Används i" sections for the detail view.
// Rendered only when there are links to show (empty → SizedBox.shrink).

import 'package:flutter/material.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/recipe/recipe_initial_plate.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/recipe/recipe_fold_section.dart';

/// Renders the "Relaterade recept" block in the recipe detail view.
///
/// Purely presentational: the parent resolves the linked recipes (from the
/// in-memory list) and passes them in via [related]. This widget never
/// touches the ServiceLocator (per lib/widgets/CLAUDE.md).
/// Hidden entirely when [related] is empty.
class RelatedRecipesSection extends StatelessWidget {
  final List<Recipe> related;

  const RelatedRecipesSection({super.key, required this.related});

  @override
  Widget build(BuildContext context) {
    if (related.isEmpty) return const SizedBox.shrink();

    return _RelatedSection(
      title: context.l10n.recipeRelatedSectionTitle,
      recipes: related,
    );
  }
}

/// Renders the "Används i" block — recipes that link TO this one.
///
/// Purely presentational: the parent computes the reverse-link list and
/// passes it in via [usedIn]. This widget never touches the ServiceLocator.
/// Hidden entirely when [usedIn] is empty.
class UsedInSection extends StatelessWidget {
  final List<Recipe> usedIn;

  const UsedInSection({super.key, required this.usedIn});

  @override
  Widget build(BuildContext context) {
    if (usedIn.isEmpty) return const SizedBox.shrink();

    return RecipeFoldSection(
      title: context.l10n.recipeUsedInSectionTitle,
      summary: context.l10n.recipeUsedInSummary(usedIn.length),
      rowPadding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
      ),
      child: _RelatedSection(title: null, recipes: usedIn),
    );
  }
}

/// Shared layout: section header + horizontal scrolling thumbnails.
class _RelatedSection extends StatelessWidget {
  /// Null when a fold row above already names the section.
  final String? title;
  final List<Recipe> recipes;

  const _RelatedSection({required this.title, required this.recipes});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // The thumbnail is an image, a gap and a two-line title; the title grows
    // with the text size, so the row's height has to as well.
    final titleStyle = AppTextStyles.labelSmall;
    final titleLine =
        MediaQuery.textScalerOf(context).scale(titleStyle.fontSize!) *
        titleStyle.height!;
    final rowHeight =
        _thumbnailSize -
        AppDimensions.space32 +
        AppDimensions.space4 +
        titleLine * 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Divider + header
        if (title != null) ...[
          const ButleryDivider(),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppDimensions.space16,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title!,
                style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
        ],
        SizedBox(
          height: rowHeight + AppDimensions.space4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppDimensions.space16,
            ),
            itemCount: recipes.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: AppDimensions.space16),
            itemBuilder: (context, index) => _RelatedThumbnail(
              key: ValueKey(recipes[index].id),
              recipe: recipes[index],
            ),
          ),
        ),
        const SizedBox(height: AppDimensions.space16),
      ],
    );
  }
}

const double _thumbnailSize = 100;

/// Square tappable thumbnail card for one related recipe.
class _RelatedThumbnail extends StatelessWidget {
  final Recipe recipe;

  const _RelatedThumbnail({super.key, required this.recipe});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = recipe.displayThumbnailUrl;

    return Semantics(
      label: context.l10n.a11yRelatedRecipeThumbnail,
      button: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: () => Navigator.pushNamed(
            context,
            Routes.recipeDetail,
            arguments: recipe,
          ),
          child: SizedBox(
            width: _thumbnailSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Image or illustration
                Container(
                  width: _thumbnailSize,
                  height: _thumbnailSize - AppDimensions.space32,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: url != null
                      ? SimpleImageWidget(
                          imageUrl: url,
                          fit: BoxFit.cover,
                          config: ImageConfig.thumbnail(
                            heroTag: ImageConfig.recipeHeroTag(recipe.id),
                          ),
                        )
                      : RecipeInitialPlate(
                          title: recipe.title,
                          letterSize:
                              (_thumbnailSize - AppDimensions.space32) * 0.35,
                        ),
                ),
                // Title below
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: AppDimensions.space4,
                  ),
                  child: Text(
                    recipe.title,
                    style: AppTextStyles.labelSmall.copyWith(
                      color: cs.onSurface,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
