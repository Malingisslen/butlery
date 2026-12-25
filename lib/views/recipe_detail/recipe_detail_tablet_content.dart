// lib/views/recipe_detail/recipe_detail_tablet_content.dart
//
// Wide-screen layout for recipe detail: the head on top, ingredients and steps
// side by side, the social rows below. Reuses the mobile sub-widgets; only the
// spatial arrangement changes.

import 'package:flutter/material.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_sharing_status.dart';
import 'package:butlery/views/recipe_detail/recipe_related_recipes_section.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/recipe/heirloom_section.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';

/// Wide layout for recipe detail content (below the SliverAppBar): title and
/// metadata, then ingredients and instructions in two columns, Om receptet,
/// sharing and comments.
class RecipeDetailTabletContent extends StatefulWidget {
  final Recipe recipe;
  final RecipeDetailViewModel viewModel;
  final bool scrollToComments;
  final RecipeDetailActions actions;
  final VoidCallback onCompare;
  final bool canAddPhoto;
  final GlobalKey? commentsKey;

  /// The notice row under the facts, built by the page that owns its data.
  final Widget? waitingRow;

  /// "Lagade detta", built by the page that owns the photo actions.
  final Widget? cookSnaps;

  /// A public copy: nothing that reads or writes the owner's social data.
  final bool publicCopy;
  final bool receivedCopy;

  /// Whether the reader may change the recipe's tags and corrections.
  final bool canManageTags;

  const RecipeDetailTabletContent({
    super.key,
    required this.recipe,
    required this.viewModel,
    required this.scrollToComments,
    required this.actions,
    required this.onCompare,
    this.canAddPhoto = false,
    this.commentsKey,
    this.waitingRow,
    this.cookSnaps,
    this.publicCopy = false,
    this.receivedCopy = false,
    this.canManageTags = false,
  });

  @override
  State<RecipeDetailTabletContent> createState() =>
      _RecipeDetailTabletContentState();
}

class _RecipeDetailTabletContentState extends State<RecipeDetailTabletContent> {
  RecipeDetailActions get _actions => widget.actions;

  @override
  Widget build(BuildContext context) {
    final recipe = widget.viewModel.recipe;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return RecipeAboutScope(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomPadding + AppDimensions.space32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecipeDetailSharedWidgets.buildTitleSection(
              context: context,
              recipe: recipe,
              viewModel: widget.viewModel,
              actions: _actions,
              onCompare: widget.onCompare,
              canAddPhoto: widget.canAddPhoto,
              publicCopy: widget.publicCopy,
              receivedCopy: widget.receivedCopy,
              waitingRow: widget.waitingRow,
            ),
            const SizedBox(height: AppDimensions.space16),
            if (recipe.heirloom != null) ...[
              HeirloomSection(
                heirloom: recipe.heirloom!,
                maxHeight: AppDimensions.heirloomTabletMaxHeight,
              ),
              const SizedBox(height: AppDimensions.space16),
            ],
            ...RecipeDetailSharedWidgets.buildBodyBlock(
              context: context,
              publicCopy: widget.publicCopy,
              receivedCopy: widget.receivedCopy,
              canManageTags: widget.canManageTags,
              recipe: recipe,
              viewModel: widget.viewModel,
              actions: _actions,
              onChanged: () => setState(() {}),
              tabbed: false,
            ),
            if (!widget.publicCopy && recipe.invitation == null) ...[
              const SizedBox(height: AppDimensions.space16),
              RecipeDetailSharingStatus(
                recipe: recipe,
                onSharingChanged: () => setState(() {}),
              ),
              const SizedBox(height: AppDimensions.space16),
              ?widget.cookSnaps,
              const SizedBox(height: AppDimensions.space16),
              RecipeDetailComments(
                key: widget.commentsKey,
                recipe: recipe,
                initiallyExpanded: widget.scrollToComments,
                onCommentPosted: () => setState(() {}),
              ),
            ],
            UsedInSection(usedIn: widget.viewModel.usedInRecipes),
            RelatedRecipesSection(related: widget.viewModel.relatedRecipes),
          ],
        ),
      ),
    );
  }
}
