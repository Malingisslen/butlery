// lib/viewmodels/recipe_form/recipe_backward_compatibility_mixin.dart

import 'package:flutter/material.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/permissions/edit_mode.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_image_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_permission_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_persistence_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_coordinator.dart';

/// Mixin providing backward compatibility methods for RecipeFormViewModel.
/// **Purpose:**
/// Maintains existing API surface for views that haven't been migrated to new architecture.
/// All methods delegate to appropriate managers while preserving legacy behavior.
/// **Categories:**
/// - Legacy save/fork operations
/// - Image picker convenience methods
/// - Controller getters for form fields
/// - List manipulation methods (ingredients, instructions, tags)
/// - Permission getters
/// - Function getters for callbacks
/// **Dependencies (required by classes using this mixin):**
/// - RecipeFormState state
/// - RecipeImageManager imageManager
/// - RecipePermissionManager permissionManager
/// - RecipePersistenceManager persistenceManager
/// - RecipeFormCoordinator coordinator
mixin RecipeBackwardCompatibilityMixin on ChangeNotifier {
  // These must be implemented by the class using this mixin
  RecipeFormState get state;
  RecipeImageManager get imageManager;
  RecipePermissionManager get permissionManager;
  RecipePersistenceManager get persistenceManager;
  RecipeFormCoordinator get coordinator;

  /// Save fork - creates a copy of the current recipe
  /// @deprecated Use forkRecipe() instead
  Future<Recipe?> saveFork() async {
    return await persistenceManager.forkRecipe();
  }

  /// Pick and upload single image
  /// @deprecated Use showImagePickerDialog() instead
  Future<void> pickAndUploadImage(BuildContext context) async {
    AppLogger.info('🎯 VIEWMODEL: pickAndUploadImage called');
    await showImagePickerDialog(context);
  }

  /// Pick single image from camera (direct, no dialog)
  Future<void> pickImageFromCamera(
    BuildContext context, {
    bool askAgain = false,
  }) async {
    AppLogger.info('🎯 VIEWMODEL: pickImageFromCamera called');
    final recipeId =
        state.originalRecipe?.id ??
        'temp_${DateTime.now().millisecondsSinceEpoch}';
    await imageManager.pickImageFromCamera(
      context,
      recipeId: recipeId,
      askAgain: askAgain,
    );
    coordinator.syncImageUrls();
  }

  /// Pick single image from gallery (direct, no dialog)
  Future<void> pickImageFromGallery(
    BuildContext context, {
    bool askAgain = false,
  }) async {
    AppLogger.info('🎯 VIEWMODEL: pickImageFromGallery called');
    final recipeId =
        state.originalRecipe?.id ??
        'temp_${DateTime.now().millisecondsSinceEpoch}';
    await imageManager.pickImageFromGallery(
      context,
      recipeId: recipeId,
      askAgain: askAgain,
    );
    coordinator.syncImageUrls();
  }

  /// Pick multiple images from gallery (direct, no dialog)
  Future<void> pickMultipleImagesFromGallery(
    BuildContext context, {
    bool askAgain = false,
  }) async {
    AppLogger.info('🎯 VIEWMODEL: pickMultipleImagesFromGallery called');
    final recipeId =
        state.originalRecipe?.id ??
        'temp_${DateTime.now().millisecondsSinceEpoch}';
    await imageManager.pickMultipleImagesFromGallery(
      context,
      recipeId: recipeId,
      askAgain: askAgain,
    );
    coordinator.syncImageUrls();
  }

  /// Legacy method - Pick multiple images (shows dialog)
  /// @deprecated Use showImagePickerDialog() instead
  Future<void> pickMultipleImages(BuildContext context) async {
    AppLogger.info('🎯 VIEWMODEL: pickMultipleImages called');
    await showImagePickerDialog(context);
  }

  /// Add image URL directly
  /// @deprecated Use addImageFromUrl() instead
  Future<void> addImageUrl(String imageUrl) async {
    await addImageFromUrl(imageUrl);
  }

  /// Remove image at specific index
  Future<void> removeImageAt(int index) async {
    if (index >= 0 && index < imageManager.imageUrls.length) {
      final imageUrl = imageManager.imageUrls[index];
      await removeImageAndCleanup(imageUrl);
    }
  }

  /// Set primary image (move to first position)
  void setPrimaryImage(String imageUrl) {
    moveImageToFirst(imageUrl);
  }

  /// Get ingredient controllers (for backward compatibility)
  List<TextEditingController> get ingredientControllers {
    return state.ingredientsManager.controllers;
  }

  /// Get instruction controllers (for backward compatibility)
  List<TextEditingController> get instructionControllers {
    return state.instructionsManager.controllers;
  }

  /// Get tag controllers (for backward compatibility)
  List<TextEditingController> get tagControllers {
    return state.tagsManager.controllers;
  }

  /// Update ingredient at index with raw user input.
  /// Stores text as-is during editing — preprocessing (approximation removal,
  /// range collapsing, etc.) is deferred to the import pipeline only.
  void updateIngredient(int index, String value) {
    state.ingredientsManager.updateAt(index, value);
    // Any edit settles the line: the user has now seen and filled it.
    if (state.ingredientSectionState.clearLineUnread(index)) notifyListeners();
  }

  /// Add new ingredient (respects max limit)
  void addIngredient() {
    if (!state.canAddIngredient) {
      // Max ingredients reached - silently ignore or could show feedback
      return;
    }
    // Coordinated: keeps the section sidecar's row list aligned.
    state.addIngredientLine();
    notifyListeners();
  }

  /// Auto-add after the last line gets text. Reads the manager, not the
  /// widget's controller list (a copy per build), so a second change before
  /// the rebuild finds an empty last line and adds nothing.
  void ensureTrailingIngredientLine() {
    final values = state.ingredientsManager.values;
    if (values.isNotEmpty && values.last.trim().isEmpty) return;
    addIngredient();
  }

  /// Remove ingredient at index
  void removeIngredient(int index) {
    state.removeIngredientLine(index);
    notifyListeners();
  }

  /// Move an ingredient EDITOR ROW (line or heading) from [fromRow] to
  /// [toRow]. The sectioned editor addresses rows, not flat line indices; the
  /// state translates a line move to the underlying manager.
  void moveIngredientRow(int fromRow, int toRow) {
    state.moveIngredientRow(fromRow, toRow);
    notifyListeners();
  }

  /// Reassign the line at editor row [fromRow] to heading [headingId] (null =
  /// ungroup) — the non-drag "Flytta till rubrik" path (WCAG-accessible).
  void moveIngredientLineToSection(int fromRow, String? headingId) {
    state.moveIngredientLineToSection(fromRow, headingId);
    notifyListeners();
  }

  /// Add a component heading ("Deg", "Fyllning") to the ingredient list.
  void addIngredientHeading() {
    state.addIngredientHeading();
    notifyListeners();
  }

  /// The dish's baked-in parts (BUT-2518/2519 del 4).
  EmbeddedPartFormState get parts => state.parts;

  /// One change to the parts; a refused change leaves the form as it was.
  PartEditFailure? editParts(
    PartEditFailure? Function(EmbeddedPartFormState parts) edit,
  ) {
    final failure = state.editParts(edit);
    if (failure == null) notifyListeners();
    return failure;
  }

  /// Remove the component heading with [id]; its lines fall to the previous
  /// group. Immediate, no confirmation (a heading carries only its label).
  void removeIngredientHeading(String id) {
    state.removeIngredientHeading(id);
    notifyListeners();
  }

  /// Step twins of the four heading actions above (BUT-2518).
  void moveInstructionRow(int fromRow, int toRow) {
    state.moveInstructionRow(fromRow, toRow);
    notifyListeners();
  }

  void moveInstructionLineToSection(int fromRow, String? headingId) {
    state.moveInstructionLineToSection(fromRow, headingId);
    notifyListeners();
  }

  void addInstructionHeading() {
    state.addInstructionHeading();
    notifyListeners();
  }

  void removeInstructionHeading(String id) {
    state.removeInstructionHeading(id);
    notifyListeners();
  }

  /// Update instruction at index
  void updateInstruction(int index, String value) {
    state.instructionsManager.updateAt(index, value);
  }

  /// Add new instruction (respects max limit)
  void addInstruction() {
    if (!state.canAddInstruction) {
      // Max instructions reached - silently ignore or could show feedback
      return;
    }
    // Coordinated: keeps the step-heading sidecar aligned (BUT-2518).
    state.addInstructionLine();
    notifyListeners();
  }

  /// Instruction twin of [ensureTrailingIngredientLine].
  void ensureTrailingInstructionLine() {
    final values = state.instructionsManager.values;
    if (values.isNotEmpty && values.last.trim().isEmpty) return;
    addInstruction();
  }

  /// Remove instruction at index
  void removeInstruction(int index) {
    state.removeInstructionLine(index);
    notifyListeners();
  }

  /// Joins step [index] with the next one; returns the joined text for the undo.
  String? mergeInstructionWithNext(int index) {
    final merged = state.mergeInstructionLineWithNext(index);
    if (merged != null) notifyListeners();
    return merged;
  }

  /// Undoes [mergeInstructionWithNext]; a no-op once the steps have moved.
  void undoInstructionMerge(
    int index,
    String merged,
    String first,
    String second,
  ) {
    if (state.splitInstructionLine(index, merged, first, second)) {
      notifyListeners();
    }
  }

  /// Reorder instruction from [oldIndex] to [newIndex]
  void reorderInstruction(int oldIndex, int newIndex) {
    state.reorderInstructionLine(oldIndex, newIndex);
    notifyListeners();
  }

  /// Update tag at index
  void updateTag(int index, String value) {
    state.tagsManager.updateAt(index, value);
  }

  /// Add new tag
  void addTag() {
    state.tagsManager.add('');
    notifyListeners();
  }

  /// Remove tag at index
  void removeTag(int index) {
    state.tagsManager.removeAt(index);
    notifyListeners();
  }

  /// Get edit mode (for backward compatibility)
  String? get editMode {
    return permissionManager.editMode;
  }

  /// Get edit mode as enum
  EditMode? get editModeEnum {
    return permissionManager.editModeEnum;
  }

  /// Function getter for adding image URL
  Function(String) get addImageUrlFunc => addImageFromUrl;

  /// Function getter for removing image at index
  Function(int) get removeImageAtFunc =>
      (int index) => removeImageAt(index);

  /// Function getter for setting primary image
  Function(String) get setPrimaryImageFunc =>
      (String url) => setPrimaryImage(url);

  /// Function getter for updating ingredient
  Function(int, String) get updateIngredientFunc =>
      (int index, String value) => updateIngredient(index, value);

  /// Function getter for adding ingredient
  Function() get addIngredientFunc =>
      () => addIngredient();

  /// Function getter for removing ingredient
  Function(int) get removeIngredientFunc =>
      (int index) => removeIngredient(index);

  /// Function getter for updating instruction
  Function(int, String) get updateInstructionFunc =>
      (int index, String value) => updateInstruction(index, value);

  /// Function getter for adding instruction
  Function() get addInstructionFunc =>
      () => addInstruction();

  /// Function getter for removing instruction
  Function(int) get removeInstructionFunc =>
      (int index) => removeInstruction(index);

  /// Function getter for updating tag
  Function(int, String) get updateTagFunc =>
      (int index, String value) => updateTag(index, value);

  /// Function getter for adding tag
  Function() get addTagFunc =>
      () => addTag();

  /// Function getter for removing tag
  Function(int) get removeTagFunc =>
      (int index) => removeTag(index);

  /// Apply portion scaling — updates ingredient controllers and portions in state.
  void scaleIngredientsToPortions(
    int newPortions,
    List<String> scaledIngredients,
  ) {
    state.setPortions(newPortions);

    final controllers = state.ingredientsManager.controllers;
    int scaledIndex = 0;
    for (
      int i = 0;
      i < controllers.length && scaledIndex < scaledIngredients.length;
      i++
    ) {
      if (controllers[i].text.trim().isNotEmpty) {
        state.ingredientsManager.updateAt(i, scaledIngredients[scaledIndex]);
        scaledIndex++;
      }
    }

    notifyListeners();
  }

  /// Show image picker dialog - must be implemented by class
  Future<void> showImagePickerDialog(BuildContext context);

  /// Add image from URL - must be implemented by class
  Future<void> addImageFromUrl(String imageUrl);

  /// Remove image and cleanup - must be implemented by class
  Future<void> removeImageAndCleanup(String imageUrl);

  /// Move image to first position - must be implemented by class
  void moveImageToFirst(String imageUrl);
}
