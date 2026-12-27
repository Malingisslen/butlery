import 'dart:collection';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart'
    show ServiceLocator;
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/photo_recipe_merge.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/viewmodels/import_base_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_state_mixin.dart';
import 'package:flutter/foundation.dart';

/// What the photo import does with the recipes an AI reading found: every one
/// goes into the recipe list, so the picker appears as it does when the phone
/// splits a page.
mixin PhotoImportAiRecipesMixin on ImportBaseViewModel, PhotoImportStateMixin {
  // Identity, not equality: a recipe the picker shows is the instance the AI
  // route made, and an index would go stale when the list is rebuilt.
  final Set<Recipe> _aiFound = HashSet<Recipe>.identity();
  int _droppedRecipeCount = 0;

  /// Recipes the AI reading saw on the photo but could not read.
  int get droppedRecipeCount => _droppedRecipeCount;

  /// Whether the AI reading, not the phone, found [recipe] in the list.
  bool isAiFoundRecipe(Recipe recipe) => _aiFound.contains(recipe);

  /// Every recipe in the list came from the AI reading, so the picker can say
  /// the user should check them.
  bool get recipesReadByAi =>
      parsedRecipeList.isNotEmpty && parsedRecipeList.every(_aiFound.contains);

  /// Merged recipes of AI-read [pages] in page order, shown as the result.
  /// One recipe behaves as a single import; more open the picker.
  @protected
  List<Recipe> showAiRecipes(
    List<PhotoAiRecipes> pages, {
    List<String> relatedNames = const [],
  }) {
    final recipes = mergePhotoRecipes(
      pages,
      untitled: AppLocale.current.llmUnknownRecipe,
    );
    parsedRecipeList
      ..clear()
      ..addAll(recipes);
    _aiFound
      ..clear()
      ..addAll(recipes);
    _droppedRecipeCount = pages.fold(0, (n, p) => n + p.droppedRecipeCount);
    _captureSnapshots(recipes);
    if (recipes.length == 1) {
      setParsedRecipe(recipes.first, relatedNames: relatedNames);
    } else {
      clearRelatedRecipeNames();
      notifyListeners();
    }
    return recipes;
  }

  // The import strategy stores a snapshot for the first recipe of a page only,
  // and a recipe joined across pages no longer has that page's lines. The
  // editor shows the review of unread lines only from a snapshot matching the
  // recipe it opens, so every recipe gets one built from what is shown.
  void _captureSnapshots(List<Recipe> recipes) {
    final cache = ServiceLocator.tryGet<ParsedRecipeCache>();
    for (final recipe in recipes) {
      ImportCorrectionSnapshot.capture(
        recipe,
        source: ImportSource.photo,
        cache: cache,
      );
    }
  }

  /// A recipe list a reading that is not the AI's replaced.
  @protected
  void forgetAiFoundRecipes() {
    _aiFound.clear();
    _droppedRecipeCount = 0;
  }

  /// Recipes the AI saw on some of [pages] but could not read, kept when the
  /// list itself came from the text route, so the user is still told.
  @protected
  void keepDroppedRecipes(Iterable<PhotoAiRecipes> pages) {
    final dropped = pages.fold(0, (n, p) => n + p.droppedRecipeCount);
    if (dropped == 0 || dropped == _droppedRecipeCount) return;
    _droppedRecipeCount = dropped;
    notifyListeners();
  }
}

/// Renders a parsed recipe back to a plain-text block for the interpreted-text
/// preview. The AI reading returns a structured recipe directly; this keeps the
/// text-review UX identical to the char-OCR path.
String recipeToReviewText(Recipe recipe) {
  final buffer = StringBuffer()..writeln(recipe.title);
  final structured = recipe.structuredIngredients;
  if (recipe.ingredients.isNotEmpty) {
    buffer.writeln();
    _writeUnderHeadings(buffer, recipe.ingredients, [
      if (structured.length == recipe.ingredients.length)
        for (final row in structured) row.section,
    ]);
  }
  if (recipe.instructions.isNotEmpty) {
    buffer.writeln();
    _writeUnderHeadings(
      buffer,
      recipe.instructions,
      recipe.core.alignedInstructionSections ?? const [],
    );
  }
  return buffer.toString().trim();
}

/// [rows] one per line, each run of a heading in [headings] opened by it. The
/// colon makes the text parsers read the line as a heading, not a row.
void _writeUnderHeadings(
  StringBuffer buffer,
  List<String> rows,
  List<String?> headings,
) {
  var current = '';
  for (var i = 0; i < rows.length; i++) {
    final heading = i < headings.length ? (headings[i]?.trim()).orEmpty() : '';
    if (heading.isNotEmpty && heading != current) {
      buffer.writeln(heading.endsWith(':') ? heading : '$heading:');
    } else if (heading.isEmpty && current.isNotEmpty) {
      // A row outside the group above must not read as part of it.
      buffer.writeln();
    }
    current = heading;
    buffer.writeln(rows[i]);
  }
}
