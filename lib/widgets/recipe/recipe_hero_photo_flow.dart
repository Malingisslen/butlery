import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/cook_snap_visibility.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/image/image_picker_dialogs.dart';

/// The camera on the recipe photo: pick or take a picture, make it the
/// recipe's cover, then ask whether it should also be a cook snap.
class RecipeHeroPhotoFlow {
  const RecipeHeroPhotoFlow._();

  static Future<void> run(BuildContext context) async {
    final recipe = context.read<RecipeDetailViewModel>().recipe;

    final source = await ImagePickerDialogs.showImageSourceDialog(context);
    if (source == null || !context.mounted) return;

    final file = await ServiceLocator.get<ImagePickerService>().pickImage(
      source,
    );
    if (file == null || !context.mounted) return;

    if (!await _setCover(context, recipe, file) || !context.mounted) return;
    await _offerCookSnap(context, recipe, file);
  }

  /// The new photo goes first so it is the cover; the others stay.
  static Future<bool> _setCover(
    BuildContext context,
    Recipe recipe,
    File file,
  ) async {
    try {
      final uploaded = await ServiceLocator.get<StorageService>()
          .uploadRecipeImage(file, recipe.id);
      if (uploaded == null) throw Exception('Upload returned no result');
      // Read again: a collaborator's edit may have landed during the upload.
      final latest = context.mounted
          ? context.read<RecipeDetailViewModel>().recipe
          : recipe;
      final outcome = await ServiceLocator.get<UnifiedRecipeService>()
          .updateRecipeContentOutcome(
            recipeId: recipe.id,
            imageUrls: [uploaded.imageUrl, ...latest.imageUrls],
          );
      if (outcome != RecipeUpdateOutcome.saved) {
        // Only a refusal before anything was written proves the new URL is
        // unreferenced; after the cache or queue write the recipe may still
        // get it, and deleting then would leave a dead cover.
        if (outcome == RecipeUpdateOutcome.refusedBeforeWrite) {
          await ServiceLocator.get<StorageService>().deleteRecipeImage(
            uploaded.imageUrl,
          );
        }
        throw Exception('Recipe update refused: $outcome');
      }
      return true;
    } catch (e) {
      AppLogger.error('Hero photo change failed: $e');
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.recipeHeroPhotoFailed,
        );
      }
      return false;
    }
  }

  static Future<void> _offerCookSnap(
    BuildContext context,
    Recipe recipe,
    File file,
  ) async {
    final also = await showButleryDialog<bool>(
      context: context,
      builder: (dialogContext) => ButleryDialog.confirm(
        title: dialogContext.l10n.recipePhotoAlsoSnapTitle,
        message: dialogContext.l10n.recipePhotoAlsoSnapBody,
        primaryLabel: dialogContext.l10n.recipePhotoAlsoSnapYes,
        cancelLabel: dialogContext.l10n.recipePhotoAlsoSnapNo,
      ),
    );
    if (also != true || !context.mounted) return;

    final choice = await askCookSnapVisibility(context, recipe);
    if (choice == null) return;

    try {
      final result = await ServiceLocator.get<CookSnapService>().addCookSnap(
        recipeId: recipe.id,
        recipeAuthorId: recipe.createdBy.orEmpty(),
        recipeName: recipe.core.title,
        source: ImageSource.gallery,
        pickedFile: file,
        visibility: choice.visibility,
      );
      if (!context.mounted) return;
      // The photo is already picked, so a null result is a failure.
      if (result == null) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.cookSnapErrorUpload,
        );
      } else if (result.queued) {
        SnackBarUtils.showInfo(context, context.l10n.cookSnapQueuedOffline);
      }
    } catch (e) {
      AppLogger.error('Hero photo cook snap failed: $e');
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.cookSnapErrorUpload,
        );
      }
    }
  }
}
