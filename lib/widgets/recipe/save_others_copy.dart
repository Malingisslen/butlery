import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

/// "Spara" on someone else's recipe: straight into the user's own recipes,
/// without the editor, and their own recipe takes the page's place (BUT-2614).
///
/// [source] is what the page is allowed to show; the caller takes public photos
/// off first. Their tags, rating and household verdicts stay behind, as on a
/// received copy. [fromProfile] is true when [source] is the copy its owner
/// shows on their profile (BUT-2525).
Future<void> saveOthersRecipeCopy(
  BuildContext context,
  Recipe source, {
  required bool fromProfile,
}) async {
  final l10n = context.l10n;
  final bars = CapturedSnackBars.capture(context);
  final uid = ServiceLocator.get<PermissionService>().currentUserId;
  final recipes = ServiceLocator.get<UnifiedRecipeService>();
  final copyId = const Uuid().v4();

  var saved = false;
  Recipe? copy;
  if (uid != null) {
    try {
      final result = await recipes.personal.addUnifiedRecipe(
        RecipeFactory.newPersonalFrom(
          source.copyWith(
            title: l10n.recipeDuplicateTitle(source.title),
            personalTagIds: const <String>[],
            personalTags: const <RecipePersonalTag>[],
            rating: null,
          ),
          ownerId: uid,
          id: copyId,
          // A menu's dish names a creator who may not have agreed to be shown.
          copiedFromUserId: source.isMenuDish ? null : source.createdBy,
          copiedFromPublicRecipeId: fromProfile ? source.id : null,
        ),
      );
      saved = result.isSuccess;
      if (saved) {
        copy = await recipes.fetchFriendRecipe(ownerId: uid, recipeId: copyId);
      }
    } catch (e) {
      AppLogger.warning('Saving a copy of a recipe failed: $e');
    }
  }

  if (!saved) {
    if (context.mounted) {
      SnackBarUtils.showFailure(context, what: l10n.sharedImportFailed);
    } else {
      bars.show(l10n.sharedImportFailed);
    }
    return;
  }
  if (!context.mounted) return;
  SnackBarUtils.showSuccess(context, l10n.recipeReceivedCopySaved);
  if (copy == null) return;
  await Navigator.of(
    context,
  ).pushReplacementNamed(Routes.recipeDetail, arguments: copy);
}
