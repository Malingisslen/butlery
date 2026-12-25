/// The recipes of a `published` feed row (BUT-2525): up to three, then
/// "Visa alla" to the profile. Shared by the friends feed and a group's feed.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/social/published_recipe.dart';
import 'package:butlery/services/recipe/public_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';

class PublishedRecipesBlock extends StatefulWidget {
  const PublishedRecipesBlock({required this.event, super.key});

  final ActivityEvent event;

  static const int _shown = 3;

  @override
  State<PublishedRecipesBlock> createState() => _PublishedRecipesBlockState();
}

class _PublishedRecipesBlockState extends State<PublishedRecipesBlock> {
  // The row being read. A second tap meanwhile would open it twice.
  String? _openingId;

  /// Opens the copy on the profile, never the friend's own recipe.
  Future<void> _open(PublishedRecipe published) async {
    if (_openingId != null) return;
    setState(() => _openingId = published.id);
    try {
      final Recipe? recipe;
      try {
        recipe = await ServiceLocator.get<PublicRecipeService>()
            .fetchPublicRecipe(
              ownerId: widget.event.actorId,
              recipeId: published.id,
            );
      } catch (e) {
        AppLogger.warning('Profile copy not read: ${e.runtimeType}');
        if (mounted) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.feedPublishedNeedsNetwork,
          );
        }
        return;
      }
      if (!mounted) return;
      if (recipe == null) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.feedPublishedGone,
        );
        return;
      }
      Navigator.of(context).pushNamed(
        Routes.recipeDetail,
        arguments: <String, dynamic>{
          'recipe': recipe,
          'readOnly': true,
          'publicCopy': true,
        },
      );
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipes = widget.event.publishedRecipes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final recipe in recipes.take(PublishedRecipesBlock._shown))
          Padding(
            key: ValueKey(recipe.id),
            padding: const EdgeInsets.only(top: AppDimensions.space4),
            child: _row(context, recipe),
          ),
        if (recipes.length > PublishedRecipesBlock._shown)
          // The dense button insets its words 12 (8 and the label's 4); moved
          // back, they start where the pictures above do.
          Transform.translate(
            offset: const Offset(-AppDimensions.space12, 0),
            child: ButleryTextButton(
              label: context.l10n.feedPublishedShowAll,
              dense: true,
              onPressed: () => Navigator.of(context).pushNamed(
                Routes.publicProfile,
                arguments: widget.event.actorId,
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, PublishedRecipe recipe) {
    return Semantics(
      label: context.l10n.a11yFeedRecipePreview,
      button: true,
      enabled: _openingId == null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(recipe),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minTouchTarget,
          ),
          child: Row(
            children: [
              RecipeThumbnail(imageUrls: [?recipe.imageUrl]),
              const SizedBox(width: AppDimensions.space8),
              Expanded(
                child: Text(
                  recipe.title,
                  style: AppTextStyles.bodyBold.copyWith(
                    // Faded while its copy is being read.
                    color: Theme.of(context).colorScheme.onSurface.withValues(
                      alpha: _openingId == recipe.id ? AppOpacity.onPaper40 : 1,
                    ),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
