import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/opened_copy.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/shared_content/shared_recipe_viewmodel.dart';

/// Opens a copy somebody sent, or the user's own recipe it became. False when
/// [shared] holds no copy.
Future<bool> openReceivedCopy(BuildContext context, SharedRecipe shared) async {
  if (shared.sentCopy == null) return false;
  final uid = ServiceLocator.get<PermissionService>().currentUserId;
  final opened = await OpenedCopy.of(
    shared,
    coordinator: ServiceLocator.get<SocialRecipeCoordinator>(),
    ownRecipe: (id) async => uid == null
        ? null
        : ServiceLocator.get<UnifiedRecipeService>().fetchFriendRecipe(
            ownerId: uid,
            recipeId: id,
          ),
  );
  if (opened == null) return false;
  if (!context.mounted) return true;
  await Navigator.pushNamed(
    context,
    Routes.recipeDetail,
    arguments: opened.routeArguments,
  );
  return true;
}

/// Opens the newest copy of [recipeId] its owner has sent the user. False when
/// there is none.
///
/// A copy the user has hidden in "Delat med mig" opens too: a yes to a new
/// request for an unchanged recipe gives the same row, still hidden and
/// without a notice.
Future<bool> openReceivedCopyOf(
  BuildContext context, {
  required String ownerId,
  required String recipeId,
}) async {
  final copies = await ServiceLocator.get<SocialRecipeCoordinator>()
      .receivedCopiesOf(ownerId: ownerId, recipeId: recipeId);
  if (copies.isEmpty) return false;
  if (!context.mounted) return true;
  return openReceivedCopy(context, copies.first);
}

/// "Spara" on a received copy: straight into the user's own recipes, without
/// the editor, and their own recipe takes the page's place.
Future<void> saveReceivedCopy(BuildContext context, SharedRecipe shared) async {
  final l10n = context.l10n;
  final bars = CapturedSnackBars.capture(context);
  final viewModel = ServiceLocator.get<SharedRecipeViewModel>();
  try {
    final (:saved, :recipe) = await viewModel.saveSentCopy(shared);
    if (!saved) {
      final words = viewModel.error ?? l10n.sharedImportFailed;
      if (context.mounted) {
        SnackBarUtils.showFailure(context, what: words);
      } else {
        bars.show(words);
      }
      return;
    }
    if (!context.mounted) return;
    SnackBarUtils.showSuccess(context, l10n.recipeReceivedCopySaved);
    if (recipe == null) return;
    await Navigator.of(context).pushReplacementNamed(
      Routes.recipeDetail,
      arguments: recipe,
    );
  } finally {
    viewModel.dispose();
  }
}
