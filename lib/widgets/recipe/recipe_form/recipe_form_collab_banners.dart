// lib/widgets/recipe/recipe_form/recipe_form_collab_banners.dart
//
// What the recipe form shows only while a stored recipe is edited: the
// collaborative-editing banner, the permissions banner and the badge in the
// top bar. Needs `CollaborativeStatusViewModel` and `RecipeFormViewModel`
// above it.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/social/collaborative/collaborative_indicators.dart';

class RecipeFormCollabBanners extends StatelessWidget {
  const RecipeFormCollabBanners({super.key, required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Selector<CollaborativeStatusViewModel, bool>(
          selector: (_, vm) => vm
              .getRecipeCollaborativeStatus(recipe.id, recipe)
              .isCollaborative,
          builder: (context, isCollaborative, child) {
            if (!isCollaborative) return const SizedBox.shrink();

            return CollaborativeIndicators.collaborativeBanner(
              title: context.l10n.socialEditingTogether,
              subtitle: context.l10n.socialChangesSyncAutomatically,
              context: context,
              contentId: recipe.id,
              contentType: 'recipe',
            );
          },
        ),
        Selector<RecipeFormViewModel, String?>(
          selector: (_, vm) => vm.editMode,
          builder: (context, _, __) {
            return CollaborativeIndicators.smartPermissionsBanner(
              context: context,
              viewModel: context.read<RecipeFormViewModel>(),
            );
          },
        ),
      ],
    );
  }
}

/// Shared editing is carried by this label and the banner, not by a tinted
/// bar.
class RecipeFormCollabStatus extends StatelessWidget {
  const RecipeFormCollabStatus({super.key, required this.recipe});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final isCollaborative = context.select<CollaborativeStatusViewModel, bool>(
      (vm) =>
          vm.getRecipeCollaborativeStatus(recipe.id, recipe).isCollaborative,
    );
    if (!isCollaborative) return const SizedBox.shrink();
    return CollaborativeIndicators.collaborativeStatusBadge(
      text: context.l10n.socialShared,
      icon: ButleryIcons.users,
    );
  }
}
