import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/services/tagging/food_correction_sender.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/sheets/sheet_notice.dart';
import 'package:butlery/widgets/tagging/tag_editor_sheet.dart';

/// Opens "Hantera taggar" from the recipe page or its "Om receptet" sheet,
/// stores what was changed and says so where it was opened, with the way back.
Future<void> manageRecipeTags(
  BuildContext context,
  RecipeDetailViewModel viewModel,
) async {
  final Recipe recipe = viewModel.recipe;
  final before = recipe.tagOverrides ?? const TagOverrides();
  final beforeMealType = recipe.core.mealType;
  final place = NoticePlace.capture(context);
  final l10n = context.l10n;
  final result = await TagEditorSheet.show(context, recipe);
  if (result == null) return;
  final overridesChanged = !_sameCorrections(result.overrides, before);
  final mealTypeChanged = result.mealType != beforeMealType;
  if (!overridesChanged && !mealTypeChanged) return;

  Future<bool> store(TagOverrides overrides, {String? mealType}) async {
    final stored = mealType == null
        ? await viewModel.updateRecipeTagOverrides(overrides)
        : await viewModel.updateRecipeTagOverrides(
            overrides,
            mealType: mealType,
          );
    if (!stored) place.failure(l10n.commonErrorOccurred);
    return stored;
  }

  if (!await store(
    result.overrides,
    mealType: mealTypeChanged ? result.mealType : null,
  )) {
    return;
  }
  if (overridesChanged) {
    unawaited(
      ServiceLocator.tryGet<FoodCorrectionSender>()?.tagsCorrected(
        recipe,
        before: before,
        after: result.overrides,
      ),
    );
  }
  place.undoable(
    l10n.tagSavedForRecipe,
    onUndo: () => unawaited(
      store(
        before,
        mealType: mealTypeChanged ? beforeMealType : null,
      ),
    ),
  );
}

/// Whether nothing was changed: every save is dated, so two that say the same
/// still differ in when they were made.
bool _sameCorrections(TagOverrides a, TagOverrides b) =>
    a ==
    TagOverrides(
      allergenOverrides: b.allergenOverrides,
      dietaryOverrides: b.dietaryOverrides,
      addedTags: b.addedTags,
      removedTags: b.removedTags,
      allergenEditedAt: b.allergenEditedAt,
      lastEditedAt: a.lastEditedAt,
    );
