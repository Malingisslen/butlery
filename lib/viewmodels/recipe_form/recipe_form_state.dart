// lib/viewmodels/recipe_form/recipe_form_state.dart

import 'dart:convert';

import 'package:butlery/viewmodels/recipe_form/portion_amounts.dart';
import 'package:butlery/viewmodels/recipe_form/clip_description.dart';
import 'package:butlery/models/recipe/recipe_owner_fields.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/core/form/form_fields_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_auto_save_manager.dart';
import 'package:butlery/viewmodels/recipe_form/contextual_error_handler.dart';
import 'package:butlery/core/errors/contextual_error_engine.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blockers.dart';
import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/utils/text/import_fractions.dart';

/// Where dictated lines were written, what was written, and how many did
/// not fit.
typedef SpokenLines = ({int start, List<String> lines, int skipped});

/// Core state management for recipe form with intelligent auto-save
class RecipeFormState extends ChangeNotifier {
  // FormFieldsManagers for dynamic fields
  late final FormFieldsManager _ingredientsManager;
  late final FormFieldsManager _instructionsManager;
  late final FormFieldsManager _tagsManager;
  late final FormFieldValidator<String> _ingredientCleanCheck;
  late final FormFieldValidator<String> _instructionCleanCheck;

  // Ingredient section headings (PR #211). Sidecar to the line manager: it
  // tracks heading positions/labels; the line VALUES stay in
  // _ingredientsManager. Kept in lockstep with every line add/remove/reorder.
  final IngredientSectionState _ingredientSectionState =
      IngredientSectionState();
  final IngredientSectionState _instructionSectionState =
      IngredientSectionState();

  // Structured ingredients captured at load, used to seed sections AND as the
  // deriver reuse source. Captured even for isTemplate loads (which null out
  // _originalRecipe) so LLM-captured sections survive the first save.
  List<RecipeIngredient>? _seedStructured;

  // The recipe was opened with ingredients and no steps, so it may be saved
  // without them.
  bool _stepsOptional = false;

  // Auto-save manager for draft persistence
  late final RecipeFormAutoSaveManager _autoSaveManager;

  // Core state
  Recipe? _originalRecipe;
  ParsedRecipe? _originalParsedRecipe;

  // BUT-1469: pre-edit parse snapshot used ONLY to diff user corrections on
  // save (all import paths). Kept separate from _originalParsedRecipe so it
  // never drives the per-ingredient confidence UI or import-source analytics —
  // heuristic snapshots carry no genuine per-field confidence.
  ParsedRecipe? _importCorrectionSnapshot;
  bool _isSaving = false;
  bool _isForking = false;
  String? _error;

  // Bumped when the fields are replaced from outside the text inputs, so a
  // view holding its own controllers knows to re-read them.
  int _restoreRevision = 0;
  int get restoreRevision => _restoreRevision;

  // Form data
  String _title = '';
  String _description = '';
  String _mealType = 'Middag';
  int? _portions;
  String _yieldText = '';
  int? _timeMinutes;
  // Source facts belong to the dish, including when a template has no original.
  int? _prepTimeMinutes;
  int? _cookTimeMinutes;
  String? _cuisine;
  String? _difficulty;
  NutritionInfo? _nutritionInfo;
  double? _rating;
  List<String> _imageUrls = [];
  String? _sourceUrl;
  TagOverrides? _tagOverrides;

  /// The signed-in person, when the form was opened as a copy of their own
  /// recipe.
  String? _templateOwnerId;

  /// Whose recipe the form was opened from, when it is someone else's: a copy
  /// saved from here says so (BUT-2660). A draft does not keep it, since an
  /// erasure cannot reach the device.
  String? _copiedFromUserId;
  // No field shows it, but an import's provenance stamp (voice, photo, link)
  // must reach the saved recipe, and an edit must not erase it.
  SourceArtefact? _sourceArtefact;
  // Baked-in parts, tied to their heading rows (BUT-2518/2519 del 4). A save
  // must not drop a missing part: the dish would read allergen-free.
  late final EmbeddedPartFormState _parts;
  // Who wrote the recipe at [_sourceUrl]; no field shows it either.
  String? _sourceAuthor;
  // The page text a link import read; no field shows it, and a new source
  // address keeps it, since it records what the recipe was read from.
  String? _sourceText;
  // A page text read back from the owner's stored copy
  // ([attachStoredSourceText]): shown as the original, never saved again.
  String? _storedSourceText;

  // CRITICAL FIX: Remove internal arrays to eliminate dual state inconsistency
  // Single source of truth is now FormFieldsManager values only

  // Constants

  /// The meal types this app OFFERS. Never bind this straight to a dropdown's
  /// `items:` — use [mealTypeOptions]. See its doc for why.
  static const List<String> mealTypes = MealTypes.all;

  /// BUT-1845: the meal types to offer for a recipe that stores [storedValue],
  /// widened to include whatever that recipe actually carries.
  ///
  /// `mealType` is a free-form `String`.
  /// `DropdownButtonFormField` asserts in its CONSTRUCTOR —
  /// so on every build, not just the first — that exactly one item matches its
  /// value. Binding `items:` to [mealTypes] while `initialValue:` holds one of
  /// those values therefore throws on build in debug and renders a blank
  /// control in release.
  ///
  /// Returns both halves together, deliberately: two functions would encode the
  /// emptiness rule twice and let a caller pass a different value to each,
  /// which is the same two-lists-that-disagree defect one scope down. One call,
  /// one read, one build.
  ///
  /// The stored value is offered PLAIN and first.
  /// Nothing was ever removed from [mealTypes] — these values come from writers
  /// that never agreed with it.
  ///
  /// An empty stored value yields `selected: null` — no item matches, so the
  /// control shows whatever the view's `hint:` says, and blank where none is
  /// declared (neither recipe-form view declares one today). Deliberate, and
  /// still strictly better than asserting.
  ///
  /// One consequence, so it is not read as a bug: the widening keys off the
  /// CURRENT value. The injected row IS selectable — picking it re-stores the
  /// same value and the row stays — but picking an OFFERED row drops it, and it
  /// cannot be got back in that session.
  static ({List<String> values, String? selected}) mealTypeOptions(
    String storedValue,
  ) => (
    values: [
      if (storedValue.isNotEmpty && !mealTypes.contains(storedValue))
        storedValue,
      ...mealTypes,
    ],
    selected: storedValue.isEmpty ? null : storedValue,
  );
  static const int maxImages = 5;
  static const int maxIngredients = 100;
  static const int maxInstructions = 50;

  RecipeFormState({Recipe? initialRecipe, bool isTemplate = false})
    : startedFromTemplate = isTemplate && initialRecipe != null {
    _initializeFormFields();
    _parts = EmbeddedPartFormState(
      ingredients: _ingredientsManager,
      steps: _instructionsManager,
      ingredientSections: _ingredientSectionState,
      stepSections: _instructionSectionState,
      maxIngredients: maxIngredients,
      maxSteps: maxInstructions,
    );
    _autoSaveManager = RecipeFormAutoSaveManager();
    _autoSaveManager.initialize(isTemplate: isTemplate);
    // A draft write ends without a keystroke, so its outcome reaches the
    // editor's indicator only through this (BUT-2224).
    _autoSaveManager.addListener(_onAutoSaveChanged);
    if (initialRecipe != null) {
      _loadRecipeData(initialRecipe, isTemplate);
    } else {
      // New recipe: one empty line slot, no headings.
      _ingredientSectionState.seedFromStructured(
        const [],
        _ingredientsManager.values.length,
      );
      _instructionSectionState.seedFromSections(
        const [],
        _instructionsManager.values.length,
      );
    }
  }

  /// Sidecar tracking ingredient component headings for the sectioned editor.
  IngredientSectionState get ingredientSectionState => _ingredientSectionState;

  /// Sidecar tracking step headings (BUT-2518), the same way.
  IngredientSectionState get instructionSectionState =>
      _instructionSectionState;

  /// The recipe text filter: really coarse words only, and only while the
  /// recipe is public on the profile or shared with someone else (Malin
  /// 2026-12-21). A private recipe is never held back for its words.
  FormFieldValidator<String> recipeTextCheck(String fieldName) =>
      FormValidators.sharedRecipeContentFilter(
        fieldName,
        isShared: _originalIsSharedWithOthers,
      );

  // memberPermissions holds the owner as admin, so the owner's own key does
  // not make a recipe shared.
  bool _originalIsSharedWithOthers() {
    final recipe = _originalRecipe;
    if (recipe == null) return false;
    if (recipe.core.showOnProfile) return true;
    // The owner reads what is suggested to a recipe one is invited to.
    if (recipe.invitation != null) return true;
    final ownerId = recipe.ownerUid;
    final members = recipe.socialData?.memberPermissions?.keys ?? const [];
    return members.any((uid) => uid != ownerId);
  }

  void _initializeFormFields() {
    // BUT-517 validators built once so the ContentFilterService lookup
    // doesn't repeat per keystroke.
    _ingredientCleanCheck = recipeTextCheck('ingredient');
    _instructionCleanCheck = recipeTextCheck('instruction');

    // CRITICAL FIX: Initialize managers with enhanced validation consistency
    _ingredientsManager = FormFieldsManager(
      initialItems: [''], // Start with one empty field
      validator: (ingredient) {
        // CRITICAL FIX: Enhanced validator with consistent validation rules
        if (ingredient == null || ingredient.trim().isEmpty) {
          return AppLocale.current.formValidationIngredientRequired;
        }
        return switch (recipeRowProblem(
          ingredient,
          maxLength: RecipeLineLimits.ingredient,
          cleanCheck: _ingredientCleanCheck,
        )) {
          RecipeRowProblem.tooLong =>
            AppLocale.current.formValidationIngredientTooLong,
          RecipeRowProblem.notAllowed => _ingredientCleanCheck(ingredient),
          null => null,
        };
      },
      onValueChanged: (index, value) {
        // CRITICAL FIX: Validation-aware change handling
        notifyListeners();
        // Trigger auto-save for ingredient changes
        _scheduleAutoSave(
          isQuickSave: true,
        ); // Ingredients are important - quick save
      },
    );

    _instructionsManager = FormFieldsManager(
      initialItems: [''], // Start with one empty field
      validator: (instruction) {
        // CRITICAL FIX: Enhanced validator with consistent validation rules
        if (instruction == null || instruction.trim().isEmpty) {
          return AppLocale.current.formValidationInstructionRequired;
        }
        return switch (recipeRowProblem(
          instruction,
          maxLength: RecipeLineLimits.step,
          cleanCheck: _instructionCleanCheck,
        )) {
          RecipeRowProblem.tooLong =>
            AppLocale.current.formValidationInstructionTooLong,
          RecipeRowProblem.notAllowed => _instructionCleanCheck(instruction),
          null => null,
        };
      },
      onValueChanged: (index, value) {
        // CRITICAL FIX: Validation-aware change handling
        notifyListeners();
        // Trigger auto-save for instruction changes
        _scheduleAutoSave(
          isQuickSave: true,
        ); // Instructions are important - quick save
      },
    );

    _tagsManager = FormFieldsManager(
      initialItems: [''], // Start with one empty field
      validator: (tag) {
        // CRITICAL FIX: Enhanced validator with consistent validation rules
        if (tag == null || tag.trim().isEmpty) {
          return null; // Tags are optional, empty is OK
        }
        if (tag.length > 50) {
          return AppLocale.current.formValidationTagTooLong;
        }
        if (tag.contains(',')) {
          return AppLocale.current.formValidationTagNoCommas;
        }
        return null; // Valid
      },
      onValueChanged: (index, value) {
        // CRITICAL FIX: Validation-aware change handling
        notifyListeners();
        // Trigger auto-save for tag changes
        _scheduleAutoSave();
      },
    );
  }

  void _loadRecipeData(Recipe recipe, bool isTemplate) {
    _originalRecipe = isTemplate ? null : recipe;

    _title = recipe.title;
    // An imported text is often longer than the field takes. A saved recipe is
    // loaded as it is.
    _description = isTemplate
        ? clipDescription(recipe.description)
        : recipe.description;
    _mealType = recipe.mealType;
    _portions = recipe.portions;
    _yieldText = recipe.core.yieldText.orEmpty();
    _timeMinutes = recipe.timeMinutes;
    _prepTimeMinutes = recipe.prepTimeMinutes;
    _cookTimeMinutes = recipe.cookTimeMinutes;
    _cuisine = recipe.cuisine;
    _difficulty = recipe.difficulty;
    _nutritionInfo = recipe.nutritionInfo;
    _rating = recipe.rating;
    _imageUrls = List<String>.from(recipe.imageUrls);
    _sourceUrl = recipe.sourceUrl;
    // A copy of someone else's recipe keeps their corrections as theirs, and
    // a copy of one's own keeps them as one's own (BUT-2607).
    final viewerId = CorrectionTrust.viewerId;
    _tagOverrides = isTemplate
        ? RecipeOwnerFields.correctionsFor(recipe.core, viewerId)
        : recipe.tagOverrides;
    _templateOwnerId = isTemplate && recipe.createdBy == viewerId
        ? viewerId
        : null;
    // A menu's dish names a creator who may not have agreed to be shown.
    _copiedFromUserId = recipe.isMenuDish || recipe.createdBy == viewerId
        ? null
        : recipe.createdBy;
    _sourceArtefact = recipe.core.sourceArtefact;
    _sourceAuthor = recipe.core.sourceAuthor;
    _sourceText = recipe.core.sourceText;
    _storedSourceText = null;
    portionAmounts.reset(isTemplate ? null : recipe.portions);

    // CRITICAL FIX: Update FormFieldsManagers directly as single source of truth
    // CRITICAL FIX: Always add an empty field at the end for auto-add behavior when editing
    final ingredients = recipe.ingredients.isNotEmpty
        ? [...recipe.ingredients, '']
        : [''];
    _stepsOptional =
        recipe.instructions.every((s) => s.trim().isEmpty) &&
        recipe.ingredients.any((i) => i.trim().isNotEmpty);
    final instructions = recipe.instructions.isNotEmpty
        ? [...recipe.instructions, '']
        : [''];
    // Only an edit or a copy of the viewer's own recipe can supply their
    // personal tag IDs. Imported labels must never be saved as manual tags.
    final ownTags = !isTemplate || _templateOwnerId != null;
    final tags = ownTags && recipe.personalTagIds?.isNotEmpty == true
        ? [...recipe.personalTagIds!, '']
        : [''];

    _ingredientsManager.updateItems(ingredients);
    _instructionsManager.updateItems(instructions);
    _tagsManager.updateItems(tags);

    // Capture structured ingredients for BOTH section seeding and deriver
    // reuse — even on template loads, where _originalRecipe is nulled out.
    // Without this, an imported recipe opened as a template would drop its
    // LLM-captured sections on first save (the discovered gap).
    _seedStructured = recipe.core.structuredIngredients;
    _ingredientSectionState.seedFromStructured(
      _seedStructured ?? const [],
      _ingredientsManager.values.length,
    );
    _instructionSectionState.seedFromSections(
      recipe.core.alignedInstructionSections ?? const [],
      _instructionsManager.values.length,
    );
    _parts.load(recipe.core.embeddedParts);
  }

  // Core getters
  Recipe? get originalRecipe => _originalRecipe;

  /// Original parsed recipe for correction tracking (set during import)
  ParsedRecipe? get originalParsedRecipe => _originalParsedRecipe;

  /// Set original parsed recipe for correction tracking
  /// Called when importing a recipe to enable diff calculation on save
  void setOriginalParsedRecipe(ParsedRecipe? parsed) {
    _originalParsedRecipe = parsed;
  }

  /// Writes an import's amounts as the recipe page shows them; the seed's raw
  /// lines follow, so the save still reuses their structured entries.
  void applyImportFractions() {
    final values = _ingredientsManager.values;
    for (var i = 0; i < values.length; i++) {
      final rewritten = ImportFractions.line(values[i]);
      if (rewritten != values[i]) _ingredientsManager.updateAt(i, rewritten);
    }
    final seed = _seedStructured;
    if (seed == null) return;
    _seedStructured = [
      for (final entry in seed)
        ImportFractions.withRaw(entry, ImportFractions.line(entry.raw)),
    ];
  }

  /// BUT-1469: pre-edit snapshot diffed against the saved recipe to capture
  /// corrections as training data, for every import path (not only URL).
  ParsedRecipe? get importCorrectionSnapshot => _importCorrectionSnapshot;

  /// Set the correction snapshot (called from the viewmodel after import).
  void setImportCorrectionSnapshot(ParsedRecipe? snapshot) {
    _importCorrectionSnapshot = snapshot;
  }

  bool get isSaving => _isSaving;
  bool get isForking => _isForking;
  String? get error => _error;
  bool get hasError => _error != null;
  bool get isEditing => _originalRecipe != null;

  /// The links to other recipes are saved on their own while the form is open;
  /// the form's save then keeps them as they are now.
  void relatedRecipesNow(List<String> ids) {
    final original = _originalRecipe;
    if (original == null) return;
    _originalRecipe = original.copyWith(
      relatedRecipeIds: List.of(ids),
      updatedAt: original.updatedAt,
    );
  }

  /// Opened with another recipe as the starting point ("Skapa kopia").
  final bool startedFromTemplate;

  // Form data getters
  String get title => _title;
  String get description => _description;
  String get mealType => _mealType;
  int? get portions => _portions;

  /// What the recipe makes, as written. Saved only while no portions are set,
  /// and kept here meanwhile so going back to "Vet inte" loses nothing.
  String get yieldText => _yieldText;
  int? get timeMinutes => _timeMinutes;
  double? get rating => _rating;
  List<String> get imageUrls => List<String>.from(_imageUrls);
  String? get sourceUrl => _sourceUrl;
  String? get sourceText => _sourceText;
  String? get originalSourceText => RecipeCore.originalTextOf(
    _sourceText ?? _storedSourceText,
    _sourceArtefact,
  );

  /// Shows [text], the page text read back from the owner's stored copy
  /// (`UnifiedRecipeService.readSourceText`), as [originalSourceText] when the
  /// form holds no page text of its own. It leaves [sourceText] alone, so the
  /// saved recipe does not carry it and a save does not write it again.
  void attachStoredSourceText(String? text) {
    final value = text == null || text.isEmpty ? null : text;
    if (value == _storedSourceText) return;
    _storedSourceText = value;
    notifyListeners();
  }

  /// The text [attachStoredSourceText] attached, or null.
  String? get storedSourceText => _storedSourceText;

  /// Drops the page text once the owner has deleted the stored copy. The
  /// form's own [sourceText] goes too, so a later save does not write the
  /// deleted text back.
  void forgetSourceText() {
    if (_sourceText == null && _storedSourceText == null) return;
    _sourceText = null;
    _storedSourceText = null;
    notifyListeners();
  }

  List<String> get ingredients => List<String>.from(_ingredientsManager.values);
  List<String> get instructions =>
      List<String>.from(_instructionsManager.values);
  List<String> get tags => List<String>.from(_tagsManager.values);
  TagOverrides? get tagOverrides => _tagOverrides;

  // Controller getters
  FormFieldsManager get ingredientsManager => _ingredientsManager;
  FormFieldsManager get instructionsManager => _instructionsManager;
  FormFieldsManager get tagsManager => _tagsManager;

  /// Check if more ingredients can be added (respects max limit)
  bool get canAddIngredient =>
      _ingredientsManager.values.length < maxIngredients;

  /// Check if more instructions can be added (respects max limit)
  bool get canAddInstruction =>
      _instructionsManager.values.length < maxInstructions;

  /// Get remaining ingredient slots
  int get remainingIngredientSlots =>
      maxIngredients - _ingredientsManager.values.length;

  /// Get remaining instruction slots
  int get remainingInstructionSlots =>
      maxInstructions - _instructionsManager.values.length;

  /// Whether Spara may save: exactly when [saveBlockers] is empty.
  bool get isValid => saveBlockers.isEmpty;

  /// The first thing that stops a save, for the words beside Spara. Null
  /// when the recipe can be saved.
  RecipeSaveBlocker? get saveBlocker => saveBlockers.firstOrNull;

  /// Everything that stops a save, in the order the form shows it.
  List<RecipeSaveBlocker> get saveBlockers => recipeSaveBlockers(
    title: _title,
    description: _description,
    titleCleanCheck: recipeTextCheck('title'),
    descriptionCleanCheck: recipeTextCheck('description'),
    ingredients: _ingredientsManager.values,
    steps: _instructionsManager.values,
    ingredientCleanCheck: _ingredientCleanCheck,
    stepCleanCheck: _instructionCleanCheck,
    bookkeepingConsistent: _bookkeepingConsistent,
    stepsOptional: _stepsOptional,
  );

  /// The managers agree with their own values and with what would be saved.
  bool _bookkeepingConsistent() {
    final ingredientValues = _ingredientsManager.values;
    final instructionValues = _instructionsManager.values;
    try {
      if (_ingredientsManager.length != ingredientValues.length ||
          _instructionsManager.length != instructionValues.length ||
          _tagsManager.length != _tagsManager.values.length) {
        return false;
      }
    } catch (e) {
      return false;
    }

    final serializedData = _serializeFormData();
    final serializedIngredients = List<String>.from(
      (serializedData['ingredients'] as List?).orEmpty(),
    );
    final serializedInstructions = List<String>.from(
      (serializedData['instructions'] as List?).orEmpty(),
    );
    return _listEquals(ingredientValues, serializedIngredients) &&
        _listEquals(instructionValues, serializedInstructions);
  }

  /// Helper method for safe list comparison to prevent null pointer crashes
  bool _listEquals(List<String>? list1, List<String>? list2) {
    if (list1 == null && list2 == null) return true;
    if (list1 == null || list2 == null) return false;
    if (list1.length != list2.length) return false;

    for (int i = 0; i < list1.length; i++) {
      if (list1[i] != list2[i]) return false;
    }
    return true;
  }

  // Auto-save getters
  bool get isAutoSaving => _autoSaveManager.isAutoSaving;
  bool get hasRecentAutoSave => _autoSaveManager.hasRecentAutoSave;
  bool get hasAutoSaveFailed => _autoSaveManager.hasAutoSaveFailed;
  int get autoSaveFailurePeriod => _autoSaveManager.autoSaveFailurePeriod;
  String? get currentDraftId => _autoSaveManager.currentDraftId;
  RecipeFormAutoSaveManager get autoSaveManager => _autoSaveManager;

  // CRITICAL FIX: Enhanced validation getters with detailed validation state
  /// Get detailed validation status for each form section
  Map<String, bool> get validationStatus => {
    'title': _title.trim().isNotEmpty,
    'ingredients': _ingredientsManager.values.any(
      (ingredient) => ingredient.trim().isNotEmpty,
    ),
    'instructions': _instructionsManager.values.any(
      (instruction) => instruction.trim().isNotEmpty,
    ),
    'managersSync': _areManagersSynchronized(),
    'dataConsistency': _isDataConsistent(),
  };

  /// Check if all FormFieldsManagers are in synchronized state
  bool _areManagersSynchronized() {
    try {
      // Verify managers are accessible and consistent
      final ingredientsOk =
          _ingredientsManager.length == _ingredientsManager.values.length;
      final instructionsOk =
          _instructionsManager.length == _instructionsManager.values.length;
      final tagsOk = _tagsManager.length == _tagsManager.values.length;
      return ingredientsOk && instructionsOk && tagsOk;
    } catch (e) {
      return false;
    }
  }

  /// Check if validation data sources match serialization data sources
  bool _isDataConsistent() {
    try {
      final serializedData = _serializeFormData();
      final serializedIngredients = List<String>.from(
        (serializedData['ingredients'] as List?).orEmpty(),
      );
      final serializedInstructions = List<String>.from(
        (serializedData['instructions'] as List?).orEmpty(),
      );
      final serializedTags = List<String>.from(
        (serializedData['tags'] as List?).orEmpty(),
      );

      return _listEquals(_ingredientsManager.values, serializedIngredients) &&
          _listEquals(_instructionsManager.values, serializedInstructions) &&
          _listEquals(_tagsManager.values, serializedTags);
    } catch (e) {
      return false;
    }
  }

  /// Empties a title a reader put in for want of one, so the form asks for it.
  void clearPlaceholderTitle() => _title = '';

  void setTitle(String title) {
    // CRITICAL FIX: Enhanced title validation with consistency checks
    final trimmedTitle = title.trim();

    // Validate title length and content
    if (trimmedTitle.length > RecipeLineLimits.title) {
      // Don't allow titles that are too long - truncate to prevent validation issues
      _title = trimmedTitle.substring(0, RecipeLineLimits.title);
    } else {
      _title = trimmedTitle;
    }

    notifyListeners();
    _scheduleAutoSave(isQuickSave: true); // Critical field - quick save
  }

  void setDescription(String description) {
    _description = description;
    notifyListeners();
    _scheduleAutoSave(isQuickSave: true); // Critical field - quick save
  }

  void setMealType(String mealType) {
    _mealType = mealType;
    notifyListeners();
    _scheduleAutoSave();
  }

  void setYieldText(String text) {
    _yieldText = text;
    notifyListeners();
    _scheduleAutoSave();
  }

  void setPortions(int? portions) {
    _portions = portions;
    notifyListeners();
    _scheduleAutoSave();
  }

  final PortionAmounts portionAmounts = PortionAmounts();

  PortionAmountsStatus get portionAmountsStatus =>
      portionAmounts.status(_portions, _ingredientsManager.values);

  /// "Räkna om till N"; only this and [undoRecalculation] restate amounts.
  void recalculateAmounts() {
    final portions = _portions;
    if (portions == null) return;
    _restateAmounts(
      portionAmounts.recalculate(portions, _ingredientsManager.values),
    );
  }

  void undoRecalculation() => _restateAmounts(
    portionAmounts.undo(_portions, _ingredientsManager.values),
  );

  void _restateAmounts(List<String> lines) {
    // [lines] may be the manager's own unmodifiable view.
    final next = List.of(lines);
    for (var i = 0; i < next.length; i++) {
      _ingredientsManager.updateAt(i, next[i]);
    }
    notifyListeners();
    _scheduleAutoSave(isQuickSave: true);
  }

  void setTimeMinutes(int? timeMinutes) {
    _timeMinutes = timeMinutes;
    notifyListeners();
    _scheduleAutoSave();
  }

  void setRating(double? rating) {
    _rating = rating;
    notifyListeners();
    _scheduleAutoSave();
  }

  void setSourceUrl(String? sourceUrl) {
    // The author belongs to the old page; a new source must not inherit it.
    if (sourceUrl != _sourceUrl) _sourceAuthor = null;
    _sourceUrl = sourceUrl;
    notifyListeners();
    _scheduleAutoSave();
  }

  void setTagOverrides(TagOverrides? overrides) {
    _tagOverrides = overrides;
    notifyListeners();
    _scheduleAutoSave();
  }

  /// Sets the personal tag names directly (from PersonalTagSelector).
  /// Replaces all current tags with the provided list.
  ///
  /// HIGH-6: Filters empty strings from input before storing.
  void setPersonalTagNames(List<String> tagNames) {
    // HIGH-6: Always filter empty strings before storing
    final cleanedTags = tagNames.where((t) => t.trim().isNotEmpty).toList();

    // Add an empty field at the end
    final tagsWithEmpty = cleanedTags.isNotEmpty
        ? [...cleanedTags, '']
        : <String>[''];
    _tagsManager.updateItems(tagsWithEmpty);
    notifyListeners();
    _scheduleAutoSave();
  }

  /// HIGH-6: Returns cleaned tag names for persistence/sync (without empty UI field).
  List<String> get personalTagNamesForSync =>
      _tagsManager.values.where((t) => t.trim().isNotEmpty).toList();

  void setImageUrls(List<String> imageUrls, {bool skipAutoSave = false}) {
    _imageUrls = List<String>.from(imageUrls);
    notifyListeners();

    // RACE CONDITION GUARD: Don't trigger autosave during save operations or when explicitly skipped
    if (!skipAutoSave && !_isSaving && !_isForking) {
      _scheduleAutoSave(
        isQuickSave: true,
        skipIfBusy: true,
      ); // Images are important - quick save with busy check
    }
  }

  void addImageUrl(String imageUrl) {
    if (_imageUrls.length < maxImages) {
      _imageUrls.add(imageUrl);
      notifyListeners();
      _scheduleAutoSave(
        isQuickSave: true,
        skipIfBusy: true,
      ); // Images are important - quick save with busy check
    }
  }

  void removeImageUrl(String imageUrl) {
    _imageUrls.remove(imageUrl);
    notifyListeners();
    _scheduleAutoSave();
  }

  void moveImageToFirst(String imageUrl) {
    if (_imageUrls.remove(imageUrl)) {
      _imageUrls.insert(0, imageUrl);
      notifyListeners();
      _scheduleAutoSave();
    }
  }

  void setSaving(bool saving) {
    _isSaving = saving;
    notifyListeners();
  }

  void setForking(bool forking) {
    _isForking = forking;
    notifyListeners();
  }

  void setError(String? error) {
    _error = error;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Set contextual error with intelligent message generation
  Future<void> setContextualError({
    required ErrorType errorType,
    required UserActionContext actionContext,
    String? technicalDetails,
    List<String>? recoveryActions,
    ErrorSeverity severity = ErrorSeverity.standard,
    Map<String, dynamic>? additionalData,
  }) async {
    final message = await ContextualErrorHandler.generateContextualError(
      errorType: errorType,
      actionContext: actionContext,
      technicalDetails: technicalDetails,
      recoveryActions: recoveryActions,
      severity: severity,
      additionalData: additionalData,
    );
    setError(message);
  }

  /// Set network-aware error with connectivity context
  Future<void> setNetworkAwareError({
    required String operation,
    String? technicalDetails,
    bool includeRecoveryAction = true,
  }) async {
    final message = await ContextualErrorHandler.generateNetworkAwareError(
      operation: operation,
      technicalDetails: technicalDetails,
      includeRecoveryAction: includeRecoveryAction,
    );
    setError(message);
  }

  /// Set permission-aware error with access context
  void setPermissionError({
    required String resource,
    required String action,
    String? reason,
    String? suggestedAction,
  }) {
    final message = ContextualErrorHandler.generatePermissionError(
      resource: resource,
      action: action,
      reason: reason,
      suggestedAction: suggestedAction,
    );
    setError(message);
  }

  /// Set error with recovery suggestions
  void setErrorWithRecovery({
    required String action,
    required String issue,
    String? recoveryAction,
  }) {
    final message = ContextualErrorHandler.generateErrorWithRecovery(
      action: action,
      issue: issue,
      recoveryAction: recoveryAction,
    );
    setError(message);
  }

  /// Show informational message for offline operations
  void setOfflineInfo(String operation) {
    final message = ContextualErrorHandler.generateOfflineInfo(operation);
    setError(message);
  }

  /// Schedule auto-save with optional quick save for critical fields
  /// [skipIfBusy] - Skip scheduling if autosave is already in progress (prevents race conditions)
  void _scheduleAutoSave({bool isQuickSave = false, bool skipIfBusy = false}) {
    // RACE CONDITION GUARD: Additional check for save operations at the form state level
    if (_isSaving || _isForking) {
      return;
    }

    final formData = _serializeFormData();
    _autoSaveManager.scheduleAutoSave(
      formData,
      isQuickSave: isQuickSave,
      skipIfBusy: skipIfBusy,
    );
  }

  /// Immediately flush any pending auto-save (e.g. when app is backgrounded).
  Future<void> flushAutoSave() async {
    if (_isSaving || _isForking) return;
    final formData = _serializeFormData();
    await _autoSaveManager.saveNow(formData);
  }

  /// Serialize current form state for auto-save
  Map<String, dynamic> _serializeFormData() {
    return {
      'title': _title,
      'description': _description,
      'mealType': _mealType,
      'portions': _portions,
      'yieldText': _yieldText,
      'amountsPortions': portionAmounts.basis,
      'timeMinutes': _timeMinutes,
      'prepTimeMinutes': _prepTimeMinutes,
      'cookTimeMinutes': _cookTimeMinutes,
      'cuisine': _cuisine,
      'difficulty': _difficulty,
      'nutritionInfo': _nutritionInfo?.toJson(),
      'rating': _rating,
      'sourceUrl': _sourceUrl,
      'sourceAuthor': _sourceAuthor,
      'sourceText': _sourceText,
      'imageUrls': _imageUrls,
      'ingredients': _ingredientsManager.values,
      'instructions': _instructionsManager.values,
      'stepsOptional': _stepsOptional,
      'ingredientSections': [
        for (final h in _ingredientSectionState.sectionsForLines()) h.orEmpty(),
      ],
      'instructionSections': [
        for (final h in _instructionSectionState.sectionsForLines())
          h.orEmpty(),
      ],
      // A missing part must survive a restored draft (BUT-2519).
      'embeddedParts': [for (final p in _parts.current ?? []) p.toMap()],
      'tags': _tagsManager.values,
      'tagOverrides': _tagOverrides?.toJson(),
    };
  }

  /// Load form state from auto-saved draft
  Future<bool> loadFromDraft(String draftId) async {
    final draftData = await _autoSaveManager.loadDraftData(draftId);
    if (draftData == null) return false;
    final partsBefore = _parts.current;

    try {
      _title = (draftData['title'] as String?).orEmpty();
      _description = (draftData['description'] as String?).orEmpty();
      _mealType = draftData['mealType'] ?? 'Middag';
      _portions = draftData['portions'];
      if (draftData.containsKey('yieldText')) {
        _yieldText = (draftData['yieldText'] as String?).orEmpty();
      }
      final basis = draftData['amountsPortions'];
      portionAmounts.reset(basis is int ? basis : null);
      _timeMinutes = draftData['timeMinutes'];
      if (draftData.containsKey('prepTimeMinutes')) {
        _prepTimeMinutes = draftData['prepTimeMinutes'] as int?;
        _cookTimeMinutes = draftData['cookTimeMinutes'] as int?;
        _cuisine = draftData['cuisine'] as String?;
        _difficulty = draftData['difficulty'] as String?;
        final facts = draftData['nutritionInfo'];
        _nutritionInfo = facts is Map
            ? NutritionInfo.fromJson(Map<String, dynamic>.from(facts))
            : null;
      }
      _rating = draftData['rating'];
      _sourceUrl = draftData['sourceUrl'];
      _sourceAuthor = draftData['sourceAuthor'] as String?;
      if (draftData.containsKey('sourceText')) {
        final draftSourceText = draftData['sourceText'];
        _sourceText = draftSourceText is String ? draftSourceText : null;
      }
      _imageUrls = List<String>.from(
        (draftData['imageUrls'] as List?).orEmpty(),
      );
      _templateOwnerId = null;
      _copiedFromUserId = null;
      _tagOverrides = draftData['tagOverrides'] != null
          ? TagOverrides.fromJson(draftData['tagOverrides'])
          : null;

      final ingredients = List<String>.from(draftData['ingredients'] ?? ['']);
      final instructions = List<String>.from(draftData['instructions'] ?? ['']);
      final tags = List<String>.from(draftData['tags'] ?? ['']);

      _ingredientsManager.updateItems(ingredients);
      _instructionsManager.updateItems(instructions);
      _tagsManager.updateItems(tags);
      _stepsOptional = _stepsOptional || draftData['stepsOptional'] == true;

      // Re-seed the section sidecar to the restored line count. Without this the
      // sidecar keeps its stale row list and SectionedIngredientListBuilder
      // renders only as many rows as the sidecar has, hiding the restored
      // ingredients (the other three line-count-changing paths — ctor,
      // _loadRecipeData, resetForm — all re-seed here too).
      _seedStructured = null;
      _ingredientSectionState.seedFromSections(
        RecipeCore.instructionSectionsFromRaw(
              draftData['ingredientSections'],
            ) ??
            const [],
        _ingredientsManager.values.length,
      );
      _instructionSectionState.seedFromSections(
        RecipeCore.instructionSectionsFromRaw(
              draftData['instructionSections'],
            ) ??
            const [],
        _instructionsManager.values.length,
      );
      // A draft from before parts existed carries no key; it keeps the parts
      // the form already holds.
      final drafted = draftData.containsKey('embeddedParts')
          ? EmbeddedPart.listFromRaw(draftData['embeddedParts']) ?? const []
          : const <EmbeddedPart>[];
      // The editor cannot remove a missing part, so one the draft lacks came
      // to the recipe after the draft was written and must not be lost.
      final draftedKeys = {for (final p in drafted) jsonEncode(p.toMap())};
      _parts.load([
        ...drafted,
        for (final p in partsBefore ?? const <EmbeddedPart>[])
          if ((p.withholdsFree || !draftData.containsKey('embeddedParts')) &&
              !draftedKeys.contains(jsonEncode(p.toMap())))
            p,
      ]);

      _autoSaveManager.continueDraft(draftId);
      _restoreRevision++;
      notifyListeners();
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Clear current draft after successful save
  ///
  /// BUT-1138: forwards to async `_autoSaveManager.clearCurrentDraft()` so
  /// the underlying SharedPreferences delete can be awaited by callers.
  Future<void> clearCurrentDraft() {
    return _autoSaveManager.clearCurrentDraft();
  }

  /// Get available drafts for recovery
  Future<List<DraftMetadata>> getAvailableDrafts() async {
    return _autoSaveManager.getAvailableDrafts();
  }

  Future<void> discardDrafts(Iterable<String> draftIds) async {
    for (final id in draftIds) {
      await _autoSaveManager.deleteDraft(id);
    }
  }

  /// Get current form data for external analysis
  Map<String, dynamic> serializeFormData() {
    return _serializeFormData();
  }

  /// Create Recipe from current form state. [saving] the opened recipe itself
  /// keeps what the form does not show: who it is shared with, the heart, the
  /// links to other recipes, cooking and ratings (BUT-2654). A copy and a
  /// suggestion do not carry them.
  Recipe createRecipe({
    bool saving = false,
    String? recipeId,
    List<String>? imageUrls,
    String? thumbnailUrl,
    HeirloomMetadata? heirloom,
  }) {
    // BUT-1667: after dispose() the field managers have cleared their values,
    // so building here would silently yield a recipe with no ingredients and
    // no instructions — which a resuming save would then WRITE over the user's
    // stored recipe. Fail loudly instead.
    if (_isDisposed) {
      throw StateError(
        'createRecipe called on a disposed RecipeFormState — the form data is '
        'already gone, so the result would be an empty recipe',
      );
    }

    final cleanIngredients = _ingredientsManager.values
        .where((ingredient) => ingredient.trim().isNotEmpty)
        .toList();
    final cleanInstructions = _instructionsManager.values
        .where((instruction) => instruction.trim().isNotEmpty)
        .toList();
    // Before the step headings are read: it gives a renamed part's step
    // heading the part's name.
    final embeddedParts = _parts.collectForSave();
    final cleanTagIds = _tagsManager.values
        .where((tag) => tag.trim().isNotEmpty)
        .toList();

    // Build rich personalTags from IDs for dual-write
    List<RecipePersonalTag>? personalTags;
    if (cleanTagIds.isNotEmpty) {
      try {
        final tagVm = ServiceLocator.get<PersonalTagViewModel>();
        personalTags = cleanTagIds.map((id) {
          final tag = tagVm.getTagById(id);
          return RecipePersonalTag.manual(
            tagId: id,
            name: tag?.name ?? id,
          );
        }).toList();
      } catch (_) {
        // Fallback: create with ID as name if VM unavailable
        personalTags = cleanTagIds
            .map((id) => RecipePersonalTag.manual(tagId: id, name: id))
            .toList();
      }
    }

    // BUT-1232: re-derive structured ingredients from the final strings so
    // manual entry and post-import edits persist aligned data instead of
    // none/stale. Unchanged lines reuse the original entry (raw match) so
    // richer import-time parses (CRF/LLM) aren't downgraded to regex output.
    // PR #211: sections (from the sidecar) are authoritative and applied in
    // lockstep with the non-empty values; reuse falls back to _seedStructured
    // so template/import loads keep their sections on first save.
    final List<RecipeIngredient>? structuredIngredients =
        cleanIngredients.isEmpty
        ? null
        : StructuredIngredientDeriver.deriveAll(
            cleanIngredients,
            reuse:
                _originalRecipe?.core.structuredIngredients ?? _seedStructured,
            sections: _ingredientSectionState.sectionsForValues(
              _ingredientsManager.values,
            ),
          );

    final stored = saving ? _originalRecipe : null;
    final storedCore = stored?.core;
    return Recipe(
      core: RecipeCore(
        id: (recipeId ?? _originalRecipe?.id).orEmpty(),
        title: _title.trim(),
        description: _description.trim(),
        mealType: _mealType,
        portions: _portions,
        yieldText: _yieldText,
        timeMinutes: _timeMinutes,
        prepTimeMinutes: _prepTimeMinutes,
        cookTimeMinutes: _cookTimeMinutes,
        cuisine: _cuisine,
        difficulty: _difficulty,
        nutritionInfo: _nutritionInfo,
        rating: _rating,
        ingredients: cleanIngredients,
        structuredIngredients: structuredIngredients,
        instructions: cleanInstructions,
        personalTagIds: cleanTagIds,
        personalTags: personalTags,
        imageUrls: imageUrls ?? _imageUrls,
        thumbnailUrl: thumbnailUrl ?? _originalRecipe?.core.thumbnailUrl,
        sourceUrl: _sourceUrl?.trim(),
        sourceAuthor: _sourceAuthor,
        sourceText: _sourceText,
        createdBy: _originalRecipe?.core.createdBy ?? _templateOwnerId,
        createdAt: (_originalRecipe?.createdAt).orNow(),
        updatedAt: clock.now(),
        tagResult: _originalRecipe?.tagResult,
        tagOverrides: _tagOverrides,
        sourceArtefact: _sourceArtefact,
        instructionSections: _stepHeadingsForSave(),
        embeddedParts: embeddedParts,
        heirloom: heirloom ?? _originalRecipe?.core.heirloom,
        isOwnerCopy: _originalRecipe?.core.isOwnerCopy ?? false,
        // An edit keeps the profile choice; the save writes the flag, so a
        // missing value here would take the recipe off the profile. A template
        // (a copy) has no original and starts private.
        showOnProfile: _originalRecipe?.core.showOnProfile ?? false,
        showOnProfileChangedAt: _originalRecipe?.core.showOnProfileChangedAt,
        isPublic: storedCore?.isPublic ?? false,
        isFavorite: storedCore?.isFavorite ?? false,
        relatedRecipeIds: storedCore?.relatedRecipeIds,
        personalTagVersion: storedCore?.personalTagVersion,
        cookCount: storedCore?.cookCount,
        lastCookedAt: storedCore?.lastCookedAt,
        nextWeekAt: storedCore?.nextWeekAt,
        ratingCount: storedCore?.ratingCount,
        averageRating: storedCore?.averageRating,
        ratingDistribution: storedCore?.ratingDistribution,
        lastRatedAt: storedCore?.lastRatedAt,
        familyAverage: storedCore?.familyAverage,
        familyRatingCount: storedCore?.familyRatingCount,
        familyLowest: storedCore?.familyLowest,
        ownLatestStars: storedCore?.ownLatestStars,
        origin: storedCore != null
            ? storedCore.origin
            : RecipeOrigin.copyFrom(_copiedFromUserId),
      ),
      type: stored?.type ?? RecipeType.personal,
      socialData: stored?.socialData,
      // BUT-2213: the revision the opened recipe was read at, so a queued
      // save is compared against the version the user actually edited.
      rev: _originalRecipe?.rev,
    );
  }

  void resetForm() {
    _originalRecipe = null;
    _isSaving = false;
    _isForking = false;
    _error = null;

    _title = '';
    _description = '';
    _mealType = 'Middag';
    _portions = null;
    _yieldText = '';
    portionAmounts.reset(null);
    _timeMinutes = null;
    _prepTimeMinutes = null;
    _cookTimeMinutes = null;
    _cuisine = null;
    _difficulty = null;
    _nutritionInfo = null;
    _rating = null;
    _imageUrls = [];
    _sourceUrl = null;
    _tagOverrides = null;
    _templateOwnerId = null;
    _copiedFromUserId = null;
    _sourceArtefact = null;
    _parts.clear();
    _sourceAuthor = null;
    _sourceText = null;
    _storedSourceText = null;
    _stepsOptional = false;

    _ingredientsManager.updateItems(['']);
    _instructionsManager.updateItems(['']);
    _tagsManager.updateItems(['']);

    _seedStructured = null;
    _ingredientSectionState.seedFromStructured(const [], 1);
    _instructionSectionState.seedFromSections(const [], 1);

    notifyListeners();
  }

  // --- Ingredient section coordination -------------------------------------
  // Every ingredient LINE mutation must keep the section sidecar's row list in
  // lockstep with the line manager's values, or sectionsForValues would
  // mis-align at save. These are the single choke points the form/UI use.

  /// Appends an empty ingredient line (auto-add on typing in the last field).
  void addIngredientLine() {
    _ingredientsManager.add('');
    _ingredientSectionState.onLineAppended();
  }

  /// Puts dictated [lines] after what is already written: the empty line at
  /// the end is filled first, then lines are added.
  SpokenLines appendSpokenIngredients(
    List<String> lines,
  ) => _appendSpoken(
    lines,
    manager: _ingredientsManager,
    addLine: addIngredientLine,
    max: maxIngredients,
    onWritten: _ingredientSectionState.clearLineUnread,
  );

  SpokenLines appendSpokenInstructions(
    List<String> lines,
  ) => _appendSpoken(
    lines,
    manager: _instructionsManager,
    addLine: addInstructionLine,
    max: maxInstructions,
  );

  SpokenLines _appendSpoken(
    List<String> lines, {
    required FormFieldsManager manager,
    required VoidCallback addLine,
    required int max,
    void Function(int index)? onWritten,
  }) {
    final spoken = [
      for (final line in lines)
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final lastIsEmpty =
        manager.values.isNotEmpty && manager.values.last.trim().isEmpty;
    final start = lastIsEmpty
        ? manager.values.length - 1
        : manager.values.length;
    var written = 0;
    final dictated = <String>[];
    for (final line in spoken) {
      final index = start + written;
      if (index >= max) break;
      if (index >= manager.values.length) addLine();
      manager.updateValue(index, line);
      onWritten?.call(index);
      written++;
      dictated.add(line);
    }
    _scheduleAutoSave(isQuickSave: true);
    notifyListeners();
    return (
      start: start,
      lines: dictated,
      skipped: spoken.length - dictated.length,
    );
  }

  /// Takes back what [appendSpokenIngredients] wrote.
  void removeSpokenIngredients(SpokenLines written) {
    _removeSpoken(
      written,
      manager: _ingredientsManager,
      removeLine: removeIngredientLine,
    );
  }

  void removeSpokenInstructions(SpokenLines written) {
    _removeSpoken(
      written,
      manager: _instructionsManager,
      removeLine: removeInstructionLine,
    );
  }

  void _removeSpoken(
    SpokenLines written, {
    required FormFieldsManager manager,
    required void Function(int index) removeLine,
  }) {
    // Only a line that still holds what was dictated is taken back: the form
    // stays editable while Ångra is on screen.
    for (var k = written.lines.length - 1; k >= 0; k--) {
      final index = written.start + k;
      if (index < manager.values.length &&
          manager.values[index] == written.lines[k]) {
        removeLine(index);
      }
    }
    if (manager.values.isEmpty) {
      manager.add('');
    }
    _scheduleAutoSave();
    notifyListeners();
  }

  /// Removes the ingredient line at flat [index], keeping the sidecar aligned.
  void removeIngredientLine(int index) {
    _ingredientSectionState.onLineRemoved(index);
    _ingredientsManager.removeAt(index);
  }

  /// Row-level reorder from the sectioned editor. Moves the row in the sidecar
  /// and, when a LINE moved, applies the equivalent flat move to the manager.
  void moveIngredientRow(int fromRow, int toRow) {
    final move = _ingredientSectionState.moveRow(fromRow, toRow);
    if (move != null) _ingredientsManager.moveAt(move.from, move.to);
  }

  /// Non-drag reassignment (WCAG): moves the line at [fromRow] under heading
  /// [headingId] (null = ungroup), keeping the manager aligned.
  void moveIngredientLineToSection(int fromRow, String? headingId) {
    final move = _ingredientSectionState.moveLineToSection(fromRow, headingId);
    if (move != null) _ingredientsManager.moveAt(move.from, move.to);
  }

  /// Appends a component heading. Returns its id, or null past the 20-cap.
  String? addIngredientHeading() => _ingredientSectionState.addHeading();

  // Step twins of the ingredient choke points above (BUT-2518): every step
  // LINE mutation keeps the step-heading sidecar in lockstep.

  void addInstructionLine() {
    _instructionsManager.add('');
    _instructionSectionState.onLineAppended();
  }

  void removeInstructionLine(int index) {
    _instructionSectionState.onLineRemoved(index);
    _instructionsManager.removeAt(index);
  }

  void moveInstructionRow(int fromRow, int toRow) {
    final move = _instructionSectionState.moveRow(fromRow, toRow);
    if (move != null) _instructionsManager.moveAt(move.from, move.to);
  }

  void moveInstructionLineToSection(int fromRow, String? headingId) {
    final move = _instructionSectionState.moveLineToSection(fromRow, headingId);
    if (move != null) _instructionsManager.moveAt(move.from, move.to);
  }

  /// Flat reorder (ReorderableListView semantics); each step keeps its heading.
  void reorderInstructionLine(int oldIndex, int newIndex) {
    // Step headings take their part's name first, so the parts find them by
    // name after the reseed below.
    _parts.collectForSave();
    final sections = _instructionSectionState.sectionsForLines();
    _instructionsManager.reorderAt(oldIndex, newIndex);
    final to = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (oldIndex < sections.length && to >= 0 && to < sections.length) {
      sections.insert(to, sections.removeAt(oldIndex));
    }
    _instructionSectionState.seedFromSections(
      sections,
      _instructionsManager.values.length,
    );
    // The reseed gives every step heading a new id; tie the parts again.
    _parts.load(_parts.current);
  }

  String? mergeInstructionLineWithNext(int index) {
    final merged = _instructionsManager.mergeWithNext(index);
    if (merged != null) _instructionSectionState.onLineRemoved(index + 1);
    return merged;
  }

  bool splitInstructionLine(
    int index,
    String merged,
    String first,
    String second,
  ) {
    final split = _instructionsManager.splitAt(index, merged, first, second);
    if (split) _instructionSectionState.onLineInsertedAfter(index);
    return split;
  }

  String? addInstructionHeading() => _instructionSectionState.addHeading();

  /// The dish's baked-in parts (BUT-2518/2519 del 4).
  EmbeddedPartFormState get parts => _parts;

  /// Runs one change to the parts. A refused change leaves the form as it
  /// was.
  PartEditFailure? editParts(
    PartEditFailure? Function(EmbeddedPartFormState parts) edit,
  ) {
    final failure = edit(_parts);
    if (failure == null) _scheduleAutoSave(isQuickSave: true);
    return failure;
  }

  void removeInstructionHeading(String id) =>
      _instructionSectionState.removeHeading(id);

  /// The step headings a save would write now.
  List<String>? get stepHeadings => _stepHeadingsForSave();

  /// The step headings as `RecipeCore.instructionSections` stores them: one
  /// per saved step, '' for none, and null when no step has one.
  List<String>? _stepHeadingsForSave() {
    final headings = [
      for (final h in _instructionSectionState.sectionsForValues(
        _instructionsManager.values,
      ))
        h.orEmpty(),
    ];
    return headings.any((h) => h.isNotEmpty) ? headings : null;
  }

  /// Removes heading [id]; its lines fall under the previous heading.
  void removeIngredientHeading(String id) =>
      _ingredientSectionState.removeHeading(id);

  bool _isDisposed = false;

  void _onAutoSaveChanged() {
    if (!_isDisposed) notifyListeners();
  }

  /// Whether [dispose] has run. Once true the form's field VALUES are gone,
  /// not just its controllers, so nothing may be built from this state.
  bool get isDisposed => _isDisposed;

  @override
  void dispose() {
    _isDisposed = true;
    _autoSaveManager.removeListener(_onAutoSaveChanged);
    _autoSaveManager.dispose();
    // BUT-1667: the three field managers own the form's TextEditingControllers;
    // without these the controllers leak on every recipe-form close.
    _ingredientsManager.dispose();
    _instructionsManager.dispose();
    _tagsManager.dispose();
    _ingredientSectionState.dispose();
    _instructionSectionState.dispose();
    super.dispose();
  }
}
