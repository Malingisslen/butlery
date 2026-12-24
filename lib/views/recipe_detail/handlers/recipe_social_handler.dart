// lib/views/recipe_detail/handlers/recipe_social_handler.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/widgets/common/share_dialog/share_sheet.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_menu_role.dart';
import 'package:butlery/widgets/recipe/recipe_invite_share_sheet.dart';

/// Recipe social action handler
/// Handles social features: sharing to friends/groups.
class RecipeSocialHandler {
  /// Show social sharing dialog
  static Future<void> showSocialShareDialog(BuildContext context) async {
    if (!context.mounted) return;

    final viewModel = context.read<RecipeDetailViewModel>();

    // BUT-2660: the user's own recipe has its own sheet once invitations are
    // on; anything else is shared as before.
    if (recipeInvitationsOn() &&
        viewModel.recipe.invitation == null &&
        recipeMenuRole(
              viewModel.recipe,
              ServiceLocator.get<PermissionService>().currentUserId,
            ) ==
            RecipeMenuRole.owner) {
      await showRecipeInviteShareSheet(context, viewModel.recipe);
      return;
    }

    final shareViewModel = ServiceLocator.get<UniversalShareDialogViewModel>();
    final friendsService = ServiceLocator.get<UnifiedFriendsService>();

    // Fetch available friends and groups
    List<UserProfile> availableFriends = [];
    try {
      // A dialog opened before the list has loaded would say there are no
      // friends.
      if (!friendsService.isInitialized) await friendsService.initialize();
      availableFriends = friendsService.friends;
    } catch (_) {
      // Silently continue with empty friends list
    }

    if (!context.mounted) return;
    final availableGroups = friendsService.categoriesList;

    await showUniversalShareSheet(
      context,
      builder: (context) => ChangeNotifierProvider.value(
        value: shareViewModel,
        child: UniversalShareDialog.recipe(
          recipe: viewModel.recipe,
          viewModel: shareViewModel,
          availableFriends: availableFriends,
          availableGroups: availableGroups,
        ),
      ),
    );
  }
}
