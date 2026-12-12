// lib/views/recipe_detail/recipe_detail_tablet_content.dart
//
// Two-column tablet layout for recipe detail. Reuses all existing sub-widgets
// from the mobile layout — only the spatial arrangement changes.

import 'package:flutter/material.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_sharing_status.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/recipe/heirloom_section.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';

/// Two-column tablet layout for recipe detail content (below the SliverAppBar).
///
/// Left column: title, metadata, allergen row, sharing, comments.
/// Right column: completeness banner, recipe content (tags, images, ingredients,
/// instructions), Om receptet.
class RecipeDetailTabletContent extends StatefulWidget {
  final Recipe recipe;
  final RecipeDetailViewModel viewModel;
  final bool scrollToComments;
  final RecipeDetailActions actions;
  final bool canAddPhoto;
  final GlobalKey? commentsKey;

  /// A public copy: nothing that reads or writes the owner's social data.
  final bool publicCopy;

  const RecipeDetailTabletContent({
    super.key,
    required this.recipe,
    required this.viewModel,
    required this.scrollToComments,
    required this.actions,
    this.canAddPhoto = false,
    this.commentsKey,
    this.publicCopy = false,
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left column: metadata + social (~40%)
          Expanded(
            flex: 4,
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: bottomPadding + AppDimensions.space32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RecipeDetailSharedWidgets.buildTitleSection(
                    context: context,
                    recipe: recipe,
                    viewModel: widget.viewModel,
                    actions: _actions,
                    canAddPhoto: widget.canAddPhoto,
                    publicCopy: widget.publicCopy,
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  // BUT-410: heirloom scan sits in the narrower left column so
                  // the parsed text has room to breathe on the right.
                  if (recipe.heirloom != null) ...[
                    HeirloomSection(
                      heirloom: recipe.heirloom!,
                      maxHeight: 420,
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],
                  if (!widget.publicCopy) ...[
                    RecipeDetailSharingStatus(
                      recipe: recipe,
                      onSharingChanged: () => setState(() {}),
                    ),
                    const SizedBox(height: AppDimensions.space16),
                    RecipeDetailComments(
                      key: widget.commentsKey,
                      recipe: recipe,
                      initiallyExpanded: widget.scrollToComments,
                      onCommentPosted: () => setState(() {}),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(width: AppDimensions.space16),

          // Right column: recipe content (~60%)
          Expanded(
            flex: 6,
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: bottomPadding + AppDimensions.space32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...RecipeDetailSharedWidgets.buildBodyBlock(
                    context: context,
                    recipe: recipe,
                    viewModel: widget.viewModel,
                    actions: _actions,
                    onChanged: () => setState(() {}),
                    tabbed: false,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
