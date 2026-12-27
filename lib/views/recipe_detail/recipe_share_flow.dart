// "Dela" in the recipe menu: which of the two share sheets opens.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/guest/guest_status.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/widgets/recipe/recipe_link_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';

/// Whether [recipe] can have an open link: [userId]'s own, personal and with
/// no members, as `isSharedWithOthers` on the server reads it. Everything else
/// the server says when a link is asked for.
bool canHaveOpenLink(Recipe recipe, String? userId) {
  final owner = recipe.ownerUid;
  return userId != null &&
      recipe.isPersonal &&
      (recipe.socialData?.memberPermissions?.isEmpty ?? true) &&
      recipe.invitation == null &&
      (owner == null || owner == userId);
}

/// [publicCopy] is a recipe the page only shows: a profile's, the
/// household's, a received copy or one behind a link.
Future<void> openRecipeShare(
  BuildContext context, {
  required Recipe recipe,
  required RecipeDetailActions actions,
  required bool publicCopy,
}) {
  final onFriends = publicCopy
      ? null
      : () => actions.showSocialShareDialog(context);
  if (!(ServiceLocator.tryGet<RecipeLinksGate>()?.isOn ?? false)) {
    return showRecipeShareSheet(
      context,
      onFriends: onFriends,
      onExternal: () => actions.shareRecipe(context),
      onCopyLink: () => actions.copyRecipeLink(context),
    );
  }
  return showRecipeLinkSheet(
    context,
    recipe: recipe,
    canHaveLink:
        !publicCopy &&
        canHaveOpenLink(
          recipe,
          ServiceLocator.get<PermissionService>().currentUserId,
        ),
    isGuest: ServiceLocator.tryGet<AuthService>()?.isGuest ?? false,
    onFriends: onFriends,
    onText: () => actions.shareRecipe(context, withLink: false),
    onTodayExternal: () => actions.shareRecipe(context),
    onTodayCopy: () => actions.copyRecipeLink(context),
  );
}
