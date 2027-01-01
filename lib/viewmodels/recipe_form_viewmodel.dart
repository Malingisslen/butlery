/// Recipe form ViewModel with state management and image handling.
/// Manages recipe creation/editing through focused managers:
/// - RecipeFormState: Form state and validation
/// - RecipeImageManager: Multi-image upload and ordering
/// - RecipePermissionManager: Role-based access control

// lib/viewmodels/recipe_form_viewmodel.dart

import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form/opened_form_contents.dart';
import 'package:butlery/viewmodels/recipe_form/part_as_own_recipe.dart';
import 'package:butlery/viewmodels/recipe_form/related_from_import.dart';
import 'package:butlery/viewmodels/recipe_form/stored_source_text.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/errors/unified_error_coordinator.dart';
import 'package:butlery/core/form/form_fields_manager.dart';

// Import upload models for image upload status and notifications
import 'package:butlery/services/upload/upload_models.dart';

// Import focused managers
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_suggestion_draft.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_image_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_auto_save_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_permission_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_persistence_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_coordinator.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_backward_compatibility_mixin.dart';

// Import for feedback loop
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/services/import/voice_transcript_assembler.dart';
import 'package:butlery/services/import/parsers/unread_line_detector.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';

// Import for per-ingredient confidence review (BUT-925)
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';

// Import for tagging validation preview
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

/// Why the last save or copy did not happen (P5-U12).
///
/// The view picks the failure's text and action from this, never from the
/// error text (content-style-guide.md:93, :95): a cause that trying again
/// cannot fix gets Stäng, the rest Försök igen.
enum RecipeSaveFailure {
  /// The form lacks a title, an ingredient or a step
  /// (RecipeFormState.isValid).
  incomplete,

  /// The user may not edit this recipe.
  noPermission,

  /// A suggestion with nothing changed in it.
  nothingChanged,

  /// The photo of a suggestion could not be sent, so neither was it.
  photoNotSent,

  /// There is no recipe to copy.
  noOriginal,

  /// The save itself did not go through; trying again can help.
  failed,
}

/// Coordinator for recipe form operations with delegation to specialized managers.
class RecipeFormViewModel extends BaseViewModel
    with
        ErrorHandlingMixin,
        ErrorCoordinatorMixin,
        RecipeBackwardCompatibilityMixin,
        WidgetsBindingObserver {
  final UnifiedRecipeService _recipeService;

  bool _disposed = false;
  bool get disposed => _disposed;

  // Tagging validation state
  List<String> _unknownIngredients = [];
  bool _isCheckingIngredients = false;
  double? _ingredientCoverage;

  /// BUT-1057: mutable, viewmodel-owned copy of the related-recipe ids.
  /// Seeded from the initial recipe at construction, then updated
  /// optimistically by link/unlink so the chip row refreshes immediately
  /// (the frozen `originalRecipe` snapshot would otherwise stay stale, and
  /// waiting on the async Firestore listener would race the UI).
  final List<String> _relatedRecipeIds = [];

  /// Parts typed in by hand that a save turns into plain headings; read
  /// BEFORE saving, then offered as recipes of their own.
  List<TypedPartDraft> typedPartDrafts() => parts.missing.typedDrafts();

  Future<bool> savePartAsOwn(TypedPartDraft draft, Recipe dish) =>
      PartAsOwnRecipe.save(_recipeService, draft, dish: dish);

  /// Sides the import named, linked to the dish once it is saved.
  final RelatedFromImport relatedFromImport;

  late final RecipeFormState _state;
  late final RecipeImageManager _imageManager;
  late final RecipePermissionManager _permissionManager;
  late final RecipePersistenceManager _persistenceManager;
  late final RecipeFormCoordinator _coordinator;
  late final UnifiedErrorCoordinator _errorCoordinator;

  @override
  RecipeFormState get state => _state;

  @override
  RecipeImageManager get imageManager => _imageManager;

  @override
  RecipePermissionManager get permissionManager => _permissionManager;

  @override
  RecipePersistenceManager get persistenceManager => _persistenceManager;

  @override
  RecipeFormCoordinator get coordinator => _coordinator;

  RecipeFormViewModel({
    UnifiedRecipeService? recipeService,
    Recipe? initialRecipe,
    bool isTemplate = false,
    List<String> relatedNames = const [],
  }) : relatedFromImport = RelatedFromImport(relatedNames),
       _recipeService =
           recipeService ?? ServiceLocator.get<UnifiedRecipeService>() {
    _state = RecipeFormState(
      initialRecipe: initialRecipe,
      isTemplate: isTemplate,
    );
    _imageManager = RecipeImageManager();
    _permissionManager = RecipePermissionManager();

    _persistenceManager = RecipePersistenceManager(
      recipeService: _recipeService,
      state: _state,
      imageManager: _imageManager,
      permissionManager: _permissionManager,
    );

    // Initialize coordinator
    _coordinator = RecipeFormCoordinator(
      state: _state,
      imageManager: _imageManager,
      permissionManager: _permissionManager,
      parentNotify: notifyListeners,
    );

    // CRITICAL FIX: Initialize unified error coordinator
    _errorCoordinator = UnifiedErrorCoordinator();
    initializeErrorCoordinator(_errorCoordinator, 'RecipeFormViewModel');

    // Set up listeners through coordinator
    _coordinator.setupManagerListeners();

    // Initialize error coordination for all managers
    _initializeManagerErrorCoordination();

    // Load permissions and images if editing existing recipe
    if (initialRecipe != null && !isTemplate) {
      // Q6-08 = A: someone else's recipe opens in suggestion mode.
      _suggestionOwnerId = _permissionManager.someoneElsesOwner(initialRecipe);
      if (initialRecipe.invitation != null) {
        _suggestion = RecipeSuggestionDraft(
          original: initialRecipe,
          state: _state,
          notify: notifyListeners,
          storage: () => ServiceLocator.tryGet<StorageService>(),
        );
      }
      _coordinator.loadInitialPermissions(initialRecipe);

      // CRITICAL FIX: Sync existing image URLs to ImageManager
      // The state loads imageUrls, but the ImageManager needs them too
      // since viewModel.imageUrls returns _imageManager.imageUrls
      if (initialRecipe.imageUrls.isNotEmpty) {
        _imageManager.setUploadedImageUrls(initialRecipe.imageUrls);
      }

      // BUT-1057: seed the mutable related-recipe list from the initial recipe.
      _relatedRecipeIds.addAll(initialRecipe.core.relatedRecipeIds ?? const []);

      // Källtext: the owner sees, and can delete, the page text kept for
      // their own recipe. A suggestion edits someone else's, whose text is
      // never readable here.
      if (_suggestionOwnerId == null) {
        unawaited(_storedSourceText.load(initialRecipe.id));
      }
    }

    // An import opens as a template, so the block above is skipped for it. The
    // photo taken from the original page still has to reach the saved recipe,
    // otherwise the source credit has no image to sit on. Own-Storage images
    // (a duplicated recipe) are deliberately left out.
    if (initialRecipe != null && isTemplate) {
      final borrowed = initialRecipe.imageUrls
          .where(
            (url) => isBorrowedImage(
              imageUrl: url,
              sourceUrl: initialRecipe.sourceUrl,
            ),
          )
          .toList();
      if (borrowed.isNotEmpty) _imageManager.setUploadedImageUrls(borrowed);
    }

    // Register lifecycle observer for auto-save on app background/kill
    WidgetsBinding.instance.addObserver(this);

    // P6-U05: a shared recipe's editor follows the live role, so a drop to
    // read-only is seen while the form is open.
    if (initialRecipe != null && !isTemplate) {
      _editAccessSub = _permissionManager
          .watchCanEdit(initialRecipe)
          .listen(_onEditAccess);
    }

    // Feedback loop: Retrieve the pre-edit parse snapshot for imported recipes
    // so saving captures the user's corrections as training data.
    // BUT-1469: keyed by recipe id (not sourceUrl) so EVERY import path
    // participates — text, photo, voice and archive imports, not just URL.
    if (initialRecipe != null && isTemplate) {
      // BUT-2280: only the recipe parsed from the heirloom scan gets it.
      _persistenceManager.pendingHeirloom =
          ServiceLocator.tryGet<HeirloomBridge>()?.takeFor(initialRecipe.id);
      final cache = ServiceLocator.tryGet<ParsedRecipeCache>();
      if (cache != null) {
        final parsed = cache.retrieve(initialRecipe.id);
        if (parsed != null) {
          // Diff-on-save applies to every import path.
          _state.setImportCorrectionSnapshot(parsed);
          _isImportReview = true;
          // Import-source analytics only apply to genuine multi-tier parses
          // (URL today), not the lighter snapshots the other strategies
          // store. A snapshot carrying per-line confidence still gets the
          // review (BUT-2158).
          final version = parsed.metadata.parserVersion;
          if (version == ImportCorrectionSnapshot.reviewParserVersion) {
            _showUnreadLines(initialRecipe, parsed);
          } else if (version !=
              ImportCorrectionSnapshot.snapshotParserVersion) {
            _state.setOriginalParsedRecipe(parsed);
          }
          _showStruckLines(initialRecipe, parsed);
          // After the review, which matches the lines as they were read.
          _state.applyImportFractions();
          AppLogger.debug(
            '📊 Retrieved parse snapshot for feedback loop: ${initialRecipe.id}',
          );
        }
      }
      // A recipe read from a YouTube video has no snapshot, since its text may
      // not be kept. It is reviewed like any other import; a copy of a saved
      // one, which has an owner, is not.
      if (!_isImportReview &&
          initialRecipe.createdBy.isNullOrEmpty &&
          YouTubeLink.isYouTube(initialRecipe.sourceUrl.orEmpty())) {
        _isImportReview = true;
        _state.applyImportFractions();
      }
      _importGaps = importGapsOf(initialRecipe);
      if (_isImportReview && _importGaps.contains(ImportGap.title)) {
        _state.clearPlaceholderTitle();
      }
      // Last, so that nothing the import itself filled in or emptied above
      // counts as the user's.
      _openedContents = OpenedFormContents(
        _state,
        () => _imageManager.imageUrls,
        relatedFromImport,
      );
    }
  }

  OpenedFormContents? _openedContents;

  /// Whether the user has changed anything since the form opened on an import
  /// or a copy. [hasUnsavedChanges] is the same question for a stored recipe.
  bool get hasOwnEdits => _openedContents?.isEdited ?? false;

  /// Cuts each editor line the reader could not read down to [_readablePart],
  /// never guessed text, and marks it unread.
  void _showUnreadLines(Recipe recipe, ParsedRecipe parsed) {
    final rows = parsed.ingredients.value ?? const [];
    final lineIndices = _lineIndicesOf(recipe, parsed);
    for (var row = 0; row < lineIndices.length; row++) {
      if (rows[row].confidence == ParseConfidence.failed) {
        _state.ingredientsManager.updateAt(
          lineIndices[row],
          _readablePart(rows[row].originalLine),
        );
        _state.ingredientSectionState.markLineUnread(lineIndices[row]);
      }
    }
  }

  /// Marks the lines that look crossed out on the photo. Their text stays: the
  /// user removes the line if it should not be there (BUT-2602).
  void _showStruckLines(Recipe recipe, ParsedRecipe parsed) {
    if (parsed.struckRows.isEmpty) return;
    _lineIndicesOf(recipe, parsed)
        .where(parsed.struckRows.contains)
        .forEach(_state.ingredientSectionState.markLineStruck);
  }

  /// The line in [recipe] each of the snapshot's rows came from: its non-empty
  /// lines, in order. Empty when the snapshot no longer matches them, so a
  /// mismatch can never empty or mark the wrong line.
  static List<int> _lineIndicesOf(Recipe recipe, ParsedRecipe parsed) {
    final rows = parsed.ingredients.value ?? const [];
    final lines = recipe.ingredients;
    final lineIndices = [
      for (var i = 0; i < lines.length; i++)
        if (lines[i].trim().isNotEmpty) i,
    ];
    if (lineIndices.length != rows.length) return const [];
    for (var row = 0; row < rows.length; row++) {
      if (rows[row].originalLine != lines[lineIndices[row]]) return const [];
    }
    return lineIndices;
  }

  // Where the image reader marked only part of a line as unread, the rest was
  // read and is kept, so the user fills in only what is missing (Malin
  // 2026-11-23). A line whose amount came out garbled has no marker to cut
  // at, so it is emptied whole.
  static String _readablePart(String line) {
    if (!line.contains(UnreadLineDetector.unreadMarker)) return '';
    return line
        .replaceAll(UnreadLineDetector.unreadMarker, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Recipe? get originalRecipe => _state.originalRecipe;

  /// Gets current recipe with form values for tag editing.
  /// Returns original recipe with current tagOverrides applied, or null if creating new.
  Recipe? get recipe {
    final original = originalRecipe;
    if (original == null) return null;
    return original.copyWith(tagOverrides: _state.tagOverrides);
  }

  bool get isSaving => _state.isSaving;
  bool get isForking => _state.isForking;

  /// Overrides [BaseViewModel.error] to surface the form/persistence error that
  /// lives in [RecipeFormState] (managers own the save/fork/delete lifecycle),
  /// rather than BaseViewModel's own `_error`. Consumers reading `.error` (the
  /// save/fork failure snackbars) keep the specific Swedish message.
  @override
  String? get error => _state.error;

  /// Overrides [BaseViewModel.hasError] for the same reason as [error]: error
  /// state is delegated to [RecipeFormState], not BaseViewModel's `_error`.
  @override
  bool get hasError => _state.hasError;
  bool get isEditing => _state.isEditing;
  bool get startedFromTemplate => _state.startedFromTemplate;
  bool get isValid => _state.isValid;
  RecipeSaveBlocker? get saveBlocker => _state.saveBlocker;
  List<RecipeSaveBlocker> get saveBlockers => _state.saveBlockers;

  /// Dictated text goes after what is written; the result goes back to
  /// [removeSpokenIngredients] for Ångra.
  SpokenLines appendSpokenIngredients(String transcript) {
    final written = _state.appendSpokenIngredients(
      splitSpokenIngredients(transcript),
    );
    notifyListeners();
    return written;
  }

  SpokenLines appendSpokenInstructions(
    String transcript,
  ) {
    final written = _state.appendSpokenInstructions(
      splitSpokenSteps(transcript),
    );
    notifyListeners();
    return written;
  }

  void removeSpokenIngredients(SpokenLines written) {
    _state.removeSpokenIngredients(written);
    notifyListeners();
  }

  void removeSpokenInstructions(SpokenLines written) {
    _state.removeSpokenInstructions(written);
    notifyListeners();
  }

  bool get isAutoSaving => _state.isAutoSaving;
  bool get hasRecentAutoSave => _state.hasRecentAutoSave;
  bool get hasAutoSaveFailed => _state.hasAutoSaveFailed;
  int get autoSaveFailurePeriod => _state.autoSaveFailurePeriod;

  /// CRITICAL: Detects unsaved changes to prevent data loss on navigation.
  bool get hasUnsavedChanges {
    if (!isEditing || originalRecipe == null) return false;

    final original = originalRecipe!;

    return (_suggestion?.hasChanges ?? false) ||
        title != original.title ||
        description != original.description ||
        mealType != original.mealType ||
        portions != original.portions ||
        (portions == null &&
            _state.yieldText.trim() != original.core.yieldText.orEmpty()) ||
        timeMinutes != original.timeMinutes ||
        rating != original.rating ||
        sourceUrl != original.sourceUrl ||
        !_dynamicListEquals(ingredients, original.ingredients) ||
        !_dynamicListEquals(instructions, original.instructions) ||
        !_listEquals(_state.stepHeadings, _savedStepHeadings(original)) ||
        !_listEquals(
          _partKeys(_state.parts.current),
          _partKeys(original.core.embeddedParts),
        ) ||
        !_dynamicListEquals(tags, original.personalTagIds) ||
        !_listEquals(_imageManager.validImageUrls, original.imageUrls);
  }

  /// The parts as comparable keys; their order in the list means nothing.
  static List<String> _partKeys(List<EmbeddedPart>? parts) => [
    for (final p in parts ?? const <EmbeddedPart>[]) jsonEncode(p.toMap()),
  ]..sort();

  /// The step headings [recipe] holds, in the shape a save writes them.
  static List<String>? _savedStepHeadings(Recipe recipe) {
    final headings = recipe.core.alignedInstructionSections;
    if (headings == null) return null;
    return headings.any((h) => h.isNotEmpty) ? headings : null;
  }

  /// Compares the live form value of a dynamic list (ingredients/instructions/
  /// tags) against the original recipe's list, ignoring the trailing empty
  /// "add new" input row the form auto-appends on load. Without this strip,
  /// a freshly opened recipe always looks edited (one extra empty entry) and
  /// the discard-changes dialog fires on back with zero real edits.
  bool _dynamicListEquals(List<String>? current, List<String>? original) {
    return _listEquals(_stripEmpty(current), _stripEmpty(original));
  }

  /// Drops empty/whitespace-only entries so the auto-added blank row (and a
  /// null original) compare equal to an otherwise-unchanged list.
  List<String> _stripEmpty(List<String>? list) {
    if (list == null) return const [];
    return list.where((e) => e.trim().isNotEmpty).toList();
  }

  bool _listEquals<T>(List<T>? list1, List<T>? list2) {
    if (list1 == null && list2 == null) return true;
    if (list1 == null || list2 == null) return false;
    if (list1.length != list2.length) return false;
    for (int i = 0; i < list1.length; i++) {
      if (list1[i] != list2[i]) return false;
    }
    return true;
  }

  String get title => _state.title;
  int get restoreRevision => _state.restoreRevision;
  String get description => _state.description;
  String get mealType => _state.mealType;
  int? get portions => _state.portions;
  int? get timeMinutes => _state.timeMinutes;
  double? get rating => _state.rating;
  List<String> get imageUrls => _imageManager.imageUrls;
  String? get sourceUrl => _state.sourceUrl;
  List<String> get ingredients => _state.ingredients;
  List<String> get instructions => _state.instructions;
  List<String> get tags => _state.tags;

  List<String> get fieldsNeedingImprovement =>
      _state.originalParsedRecipe?.fieldsNeedingImprovement ?? [];

  Set<ImportGap> _importGaps = const {};

  /// What the recipe lacked when it was opened from an import.
  Set<ImportGap> get importGaps => _importGaps;

  /// Closes the box for [gap] for the rest of this review.
  void dismissImportGap(ImportGap gap) {
    _importGaps = {..._importGaps}..remove(gap);
    notifyListeners();
  }

  bool _isImportReview = false;

  /// True while a recipe that came from an import is being reviewed.
  bool get isImportReview => _isImportReview;

  /// Fields the import was unsure about, and one more when ingredient lines
  /// could not be read at all.
  int get importFieldsToCheck =>
      fieldsNeedingImprovement.length + (unreadIngredientLinesLeft > 0 ? 1 : 0);

  Future<void> discardCurrentDraft() => _state.clearCurrentDraft();

  /// The text the import was read from, for the Original tab; null when none
  /// was kept.
  String? get originalSourceText => _state.originalSourceText;

  /// Source lines of ingredients the import was unsure about or could not read.
  List<String> get uncertainSourceLines => [
    for (final row
        in _state.originalParsedRecipe?.ingredients.value ?? const [])
      if (row.confidence == ParseConfidence.low ||
          row.confidence == ParseConfidence.failed)
        row.originalLine,
  ];

  /// Ingredient lines the import could not read and the user has not touched
  /// since. Spara stays enabled; the view asks before saving with any left.
  int get unreadIngredientLinesLeft =>
      _state.ingredientSectionState.unreadLineCount;

  FormFieldsManager get ingredientsManager => _state.ingredientsManager;
  FormFieldsManager get instructionsManager => _state.instructionsManager;
  FormFieldsManager get tagsManager => _state.tagsManager;

  bool get isUploadingImage => _imageManager.isUploadingImage;
  String? get imageUploadError => _imageManager.imageUploadError;
  bool get hasImageUploadError => _imageManager.hasImageUploadError;
  bool get canAddMoreImages => _imageManager.canAddMoreImages;
  Map<String, ImageUploadStatus> get imageUploadStatuses =>
      _imageManager.imageUploadStatuses;
  Map<String, dynamic> get uploadQueueSummary =>
      _imageManager.uploadQueueSummary;

  String? get uploadQueueStatusText {
    final summary = uploadQueueSummary;
    return summary['statusText'] as String?;
  }

  int get uploadProgressPercentage {
    final summary = uploadQueueSummary;
    return summary['progressPercentage'] as int;
  }

  bool get hasActiveUploads {
    final summary = uploadQueueSummary;
    return summary['hasActivity'] as bool;
  }

  int get failedUploadsCount {
    final summary = uploadQueueSummary;
    return summary['failed'] as int;
  }

  // Tagging validation getters
  List<String> get unknownIngredients => List.unmodifiable(_unknownIngredients);
  bool get hasUnknownIngredients => _unknownIngredients.isNotEmpty;
  bool get isCheckingIngredients => _isCheckingIngredients;
  double? get ingredientCoverage => _ingredientCoverage;

  double getImageUploadProgress(String pathOrUrl) =>
      _imageManager.getUploadProgress(pathOrUrl);

  ImageUploadStatus? getImageUploadStatus(String pathOrUrl) =>
      _imageManager.imageUploadStatuses[pathOrUrl];

  Future<void> retryImageUpload(String pathOrUrl) async {
    await _imageManager.retryFailedUpload(pathOrUrl);
  }

  Future<void> cancelImageUpload(String pathOrUrl) async {
    await _imageManager.removeImageAndCleanup(pathOrUrl);
  }

  /// BUT-932: restore the most recently removed image (undo path for the
  /// trash-icon mis-tap). Returns true if a restoration happened.
  bool restoreLastImageDeletion() => _imageManager.restoreLastImageDeletion();

  /// BUT-932: whether an undo is currently available.
  bool get hasPendingImageDeletion => _imageManager.pendingDeleteCount > 0;

  Future<void> retryAllFailedUploads() async {
    await _imageManager.retryAllFailedUploads();
  }

  void cancelAllActiveUploads() {
    _imageManager.cancelAllActiveUploads();
  }

  void clearAllFailedUploads() {
    _imageManager.clearAllFailedUploads();
  }

  Map<String, dynamic> get uploadManagementSummary =>
      _imageManager.uploadManagementSummary;

  bool get canBulkRetry =>
      uploadManagementSummary['canBulkRetry'] as bool? ?? false;

  bool get canBulkCancel =>
      uploadManagementSummary['canBulkCancel'] as bool? ?? false;

  bool get hasRetryableFailures => _imageManager.hasRetryableFailures;

  static Stream<UploadNotificationEvent> get uploadNotificationStream =>
      RecipeImageManager.notificationStream;

  bool get canEdit => _permissionManager.canEdit;
  bool get canView => _permissionManager.canView;
  bool get canShare => _permissionManager.canShare;

  bool get canInvite => _permissionManager.canInvite;
  bool get canDelete => _permissionManager.canDelete;
  bool get isOwner => _permissionManager.isOwner;
  bool get hasPermissions => _permissionManager.hasPermissions;

  /// BUT-1845. The meal types to offer for a recipe storing [storedValue].
  ///
  /// There is deliberately no `mealTypes` re-export beside this one: binding a
  /// dropdown's `items:` to the bare vocabulary is the defect this replaced, so
  /// the wrong thing is not spellable through this class. The bare list still
  /// exists as [RecipeFormState.mealTypes] for non-dropdown callers, which cannot assert.
  static ({List<String> values, String? selected}) mealTypeOptions(
    String storedValue,
  ) => RecipeFormState.mealTypeOptions(storedValue);

  static const int maxImages = RecipeFormState.maxImages;

  bool get isFirstRecipe => _persistenceManager.isFirstRecipe;

  /// Why the last [saveRecipe] or [forkRecipe] returned null; null after a
  /// success.
  RecipeSaveFailure? get lastSaveFailure => _lastSaveFailure;
  RecipeSaveFailure? _lastSaveFailure;

  StreamSubscription<bool>? _editAccessSub;
  bool _editAccessLost = false;

  /// The last live answer to "may I edit this recipe", null until the first.
  /// A lowered role is a change from true to false seen while the form is
  /// open, as on the shopping list and the group menu: a first answer of
  /// false (a live participants map that does not list a legitimate editor)
  /// is not a change, and never closes the editor.
  bool? _couldEdit;

  /// P6-U05: the role on this shared recipe dropped to read-only while the
  /// form was open. From then on no save reaches the recipe; the view closes
  /// the editor, says why, and offers anything unsaved as the user's own copy
  /// ([forkRecipe] writes only to the user's own library).
  bool get editAccessLost => _editAccessLost;

  void _onEditAccess(bool canEdit) {
    final couldEdit = _couldEdit;
    _couldEdit = canEdit;
    if (couldEdit != true || canEdit || _editAccessLost || _disposed) return;
    _editAccessLost = true;
    _permissionManager.markEditAccessLost();
    notifyListeners();
  }

  /// Q6-08 = A (produktbeslut 2026-09-27): the
  /// owner of the recipe being edited when it is someone else's. Set once,
  /// from the recipe's owner id, when the form opens.
  String? _suggestionOwnerId;

  /// Whether this form edits someone else's recipe. Then Spara never writes
  /// the recipe: it sends the edit to the owner as a suggestion
  /// ([saveRecipe]).
  bool get suggestsChange => _suggestionOwnerId != null;

  /// Set when the recipe is one the user is invited to (BUT-2660): the
  /// suggestion can then hold tags, a photo and the source too. A member of a
  /// shared recipe suggests its text alone.
  RecipeSuggestionDraft? get suggestion => _suggestion;
  RecipeSuggestionDraft? _suggestion;

  late final StoredSourceText _storedSourceText = StoredSourceText(
    state: _state,
    recipeService: _recipeService,
    notify: notifyListeners,
    isDisposed: () => _disposed,
  );

  bool get hasStoredSourceText => _storedSourceText.isPresent;
  bool get isDeletingStoredSourceText => _storedSourceText.isDeleting;
  Future<bool> deleteStoredSourceText() => _storedSourceText.delete();

  Future<Recipe?> saveRecipe() async {
    _lastSaveFailure = null;
    if (suggestsChange) return _suggestChange(_suggestionOwnerId!);
    final saved = await _persistenceManager.saveRecipe(
      onNotify: _coordinator.safeNotifyParent,
    );
    if (saved == null && !_disposed) {
      // The same checks, in the same order, that the persistence manager
      // refuses on before it writes.
      _lastSaveFailure = !_state.isValid
          ? RecipeSaveFailure.incomplete
          : !_permissionManager.canEdit
          ? RecipeSaveFailure.noPermission
          : RecipeSaveFailure.failed;
    }
    if (saved != null) {
      unawaited(relatedFromImport.link(saved.id, _recipeService.linkRecipes));
    }
    return saved;
  }

  /// Q6-12 = B: whether the last suggestion sent replaced the member's
  /// waiting one, so the view says so when it confirms.
  bool get lastSuggestionReplaced => _lastSuggestionReplaced;
  bool _lastSuggestionReplaced = false;

  /// Q6-08 = A: sends the form as a suggestion to [ownerId]. Nothing is
  /// written to the recipe, and the draft is cleared only once the
  /// suggestion is kept. A suggestion that already waits is replaced by this
  /// one (Q6-12 = B). Returns the suggested recipe, or null with
  /// [lastSaveFailure] saying why.
  Future<Recipe?> _suggestChange(String ownerId) async {
    final original = _state.originalRecipe;
    final uid = _permissionManager.currentUserId;
    if (!_state.isValid) {
      _lastSaveFailure = RecipeSaveFailure.incomplete;
      return null;
    }
    final service = ServiceLocator.tryGet<RecipeSuggestionService>();
    if (original == null || uid == null || service == null) {
      _lastSaveFailure = RecipeSaveFailure.failed;
      return null;
    }
    if (_state.isSaving) return null;
    _state.setSaving(true);
    try {
      final edited = _state.createRecipe(
        recipeId: original.id,
        imageUrls: original.imageUrls,
      );
      final kept =
          await (_suggestion?.send(
                service,
                edited: edited,
                ownerId: ownerId,
                suggesterId: uid,
              ) ??
              service.suggestEdit(
                edited: edited,
                ownerId: ownerId,
                suggesterId: uid,
              ));
      _lastSuggestionReplaced = kept.wasReplaced;
      try {
        await _state.clearCurrentDraft();
      } catch (e) {
        // The suggestion is kept; a draft left behind expires on its own
        AppLogger.warning('Suggestion sent, draft not cleared: $e');
      }
      return edited;
    } on RecipeSuggestionEmpty {
      _lastSaveFailure = RecipeSaveFailure.nothingChanged;
      return null;
    } on SuggestionPhotoNotSent {
      _lastSaveFailure = RecipeSaveFailure.photoNotSent;
      return null;
    } catch (e) {
      AppLogger.error('The suggestion could not be kept', e);
      _lastSaveFailure = RecipeSaveFailure.failed;
      return null;
    } finally {
      if (!_disposed) _state.setSaving(false);
    }
  }

  Future<Recipe?> forkRecipe() async {
    _lastSaveFailure = null;
    final forked = await _persistenceManager.forkRecipe();
    if (forked == null && !_disposed) {
      _lastSaveFailure = _state.originalRecipe == null
          ? RecipeSaveFailure.noOriginal
          : RecipeSaveFailure.failed;
    }
    return forked;
  }

  Future<bool> deleteRecipe() async {
    return await _persistenceManager.deleteRecipe();
  }

  void _onStateError() {
    if (_disposed) return;
    if (_state.hasError) {
      reportError(
        source: ErrorSource.formValidation,
        message: _state.error!,
        severity: ErrorSeverity.medium,
      );
    }
  }

  void _onImageError() {
    if (_disposed) return;
    if (_imageManager.hasImageUploadError) {
      reportError(
        source: ErrorSource.imageUpload,
        message: _imageManager.imageUploadError!,
        severity: ErrorSeverity.high,
        actions: [ErrorRecoveryAction.retry, ErrorRecoveryAction.ignore],
      );
    }
  }

  void _initializeManagerErrorCoordination() {
    _state.addListener(_onStateError);
    _imageManager.addListener(_onImageError);
  }

  UnifiedErrorCoordinator get errorCoordinator => _errorCoordinator;

  Future<List<DraftMetadata>> getAvailableDrafts() async {
    return await _state.getAvailableDrafts();
  }

  /// "Släng" in the draft question: the only choice that deletes a draft
  Future<void> discardDrafts(Iterable<String> draftIds) {
    return _state.discardDrafts(draftIds);
  }

  Future<bool> loadFromDraft(String draftId) async {
    try {
      final success = await _state.loadFromDraft(draftId);
      return success;
    } catch (e) {
      AppLogger.error('Error loading draft in ViewModel: $e');
      return false;
    }
  }

  Map<String, dynamic> serializeCurrentFormData() {
    return _state.serializeFormData();
  }

  void setTitle(String title) {
    _state.setTitle(title);
  }

  void setDescription(String description) {
    _state.setDescription(description);
  }

  void setMealType(String mealType) {
    _state.setMealType(mealType);
  }

  void setPortions(int? portions) {
    _state.setPortions(portions);
  }

  String get yieldText => _state.yieldText;

  void setYieldText(String text) {
    _state.setYieldText(text);
  }

  void setTimeMinutes(int? timeMinutes) {
    _state.setTimeMinutes(timeMinutes);
  }

  void setRating(double? rating) {
    _state.setRating(rating);
  }

  void setSourceUrl(String? sourceUrl) {
    _state.setSourceUrl(sourceUrl);
  }

  void setTagOverrides(TagOverrides overrides) {
    _state.setTagOverrides(overrides);
  }

  /// Sets personal tag names from PersonalTagSelector.
  void setPersonalTagNames(List<String> tagNames) {
    _state.setPersonalTagNames(tagNames);
  }

  void setPortionsFromDouble(double? portions) {
    setPortions(portions?.toInt());
  }

  void setTimeMinutesFromDouble(double? timeMinutes) {
    setTimeMinutes(timeMinutes?.toInt());
  }

  @override
  Future<void> showImagePickerDialog(BuildContext context) async {
    AppLogger.info('VIEWMODEL: showImagePickerDialog called');
    final recipeId =
        _state.originalRecipe?.id ??
        'temp_${DateTime.now().millisecondsSinceEpoch}';
    AppLogger.info('VIEWMODEL: Using recipeId for image upload: $recipeId');
    await _imageManager.showImagePickerDialog(context, recipeId: recipeId);
    AppLogger.info('VIEWMODEL: _imageManager.showImagePickerDialog completed');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppLogger.info(
        'VIEWMODEL: Running _syncImageUrls in post-frame callback',
      );
      _coordinator.syncImageUrls();
    });
  }

  @override
  Future<void> addImageFromUrl(String imageUrl) async {
    await _imageManager.addImageFromUrl(imageUrl);
    _coordinator.syncImageUrls();
  }

  Future<void> uploadImageFromFile(XFile imageFile) async {
    final recipeId =
        _state.originalRecipe?.id ??
        'temp_${DateTime.now().millisecondsSinceEpoch}';
    await _imageManager.uploadImageFromFile(imageFile, recipeId);
    _coordinator.syncImageUrls();
  }

  @override
  Future<void> removeImageAndCleanup(String imageUrl) async {
    await _imageManager.removeImageAndCleanup(imageUrl);
    _coordinator.syncImageUrls();
  }

  @override
  void moveImageToFirst(String imageUrl) {
    _imageManager.moveImageToFirst(imageUrl);
    _coordinator.syncImageUrls();
  }

  void reorderImages(int oldIndex, int newIndex) {
    _imageManager.reorderImages(oldIndex, newIndex);
    _coordinator.syncImageUrls();
  }

  Future<void> updateUserPermission(
    String userId,
    ResourcePermission permission,
  ) async {
    if (_state.originalRecipe == null) return;
    _permissionManager.updateUserPermission(
      _state.originalRecipe!.id,
      userId,
      permission,
    );
  }

  Future<void> shareRecipeWithUser(
    String userId,
    ResourcePermission permission,
  ) async {
    if (_state.originalRecipe == null) return;
    _permissionManager.shareRecipeWithUser(
      _state.originalRecipe!.id,
      userId,
      permission,
    );
  }

  bool canPerformAction(String action) {
    return _permissionManager.canPerformAction(action);
  }

  bool canEditField(String fieldName) {
    return _permissionManager.canEditField(fieldName);
  }

  /// Checks if ingredients are recognized by the tagging system.
  ///
  /// This provides a preview of which ingredients will be used for
  /// automatic tagging, helping users understand potential tagging gaps.
  ///
  /// Returns the list of unrecognized ingredients.
  Future<List<String>> checkIngredientRecognition() async {
    if (_disposed) return [];

    _isCheckingIngredients = true;
    notifyListeners();

    try {
      final lookupService = ServiceLocator.get<IngredientLookupService>();
      final ingredientList = _state.ingredients
          .where((i) => i.trim().isNotEmpty)
          .toList();

      if (ingredientList.isEmpty) {
        _unknownIngredients = [];
        _ingredientCoverage = null;
        return [];
      }

      final result = await lookupService.lookupIngredients(ingredientList);

      _unknownIngredients = result.unmatched;
      _ingredientCoverage = result.coverage;

      return _unknownIngredients;
    } catch (e) {
      AppLogger.warning(
        'Failed to check ingredient recognition: $e',
        'RecipeFormViewModel',
      );
      return [];
    } finally {
      _isCheckingIngredients = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  /// Clears the ingredient recognition check results.
  void clearIngredientCheck() {
    _unknownIngredients = [];
    _ingredientCoverage = null;
    _isCheckingIngredients = false;
    notifyListeners();
  }

  // ── BUT-1057: related-recipe link/unlink ──────────────────────────────────

  /// Current linked recipe ids (unmodifiable view of the viewmodel-owned list).
  List<String> get relatedRecipeIds => List.unmodifiable(_relatedRecipeIds);

  /// Related recipes resolved to (id, title) records for presentation.
  /// The title is looked up via the recipe service; when the target recipe is
  /// not in memory (e.g. a friend's recipe not loaded) the id is used as a
  /// fallback label. Resolving here keeps the editor widget purely
  /// presentational — it never touches the ServiceLocator.
  List<({String id, String title})> get relatedRecipes {
    return _relatedRecipeIds.map((id) {
      final recipe = _recipeService.getRecipeById(id);
      return (id: id, title: recipe?.title ?? id);
    }).toList();
  }

  /// Creates a symmetric link between this recipe and [targetId].
  /// On success, optimistically adds [targetId] to the local list and notifies
  /// listeners so the chip row refreshes without a full save. On failure the
  /// local list is left unchanged.
  Future<bool> linkRelatedRecipe(String targetId) async {
    final id = originalRecipe?.id;
    if (id == null || id == targetId) return false;
    final ok = await _recipeService.linkRecipes(id, targetId);
    if (_disposed) return ok;
    if (ok && !_relatedRecipeIds.contains(targetId)) {
      _relatedRecipeIds.add(targetId);
      _state.relatedRecipesNow(_relatedRecipeIds);
      notifyListeners();
    }
    return ok;
  }

  /// Removes the symmetric link between this recipe and [targetId].
  /// On success, optimistically removes [targetId] from the local list and
  /// notifies listeners. On failure the local list is left unchanged.
  Future<bool> unlinkRelatedRecipe(String targetId) async {
    final id = originalRecipe?.id;
    if (id == null) return false;
    final ok = await _recipeService.unlinkRecipes(id, targetId);
    if (_disposed) return ok;
    if (ok && _relatedRecipeIds.remove(targetId)) {
      _state.relatedRecipesNow(_relatedRecipeIds);
      notifyListeners();
    }
    return ok;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _state.flushAutoSave();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_editAccessSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    clearComponentErrors();

    // Remove error coordination listeners before disposing managers
    _state.removeListener(_onStateError);
    _imageManager.removeListener(_onImageError);

    // CRITICAL: Cancel uploads FIRST to prevent race condition crashes
    _imageManager.cancelAllUploads();

    // BUT-1667: kill the save path FIRST. `_state.dispose()` tears down the
    // field managers, which clears the ingredient/instruction/tag VALUES as
    // well as their controllers — an in-flight save resuming after its image
    // upload would then build a recipe with empty lists and overwrite the
    // user's stored one. Setting the persistence manager's disposed flag here
    // makes its existing bail-out guards actually fire.
    _persistenceManager.dispose();

    // BUT-1667: the coordinator was never disposed, so its manager listeners
    // outlived the form and its own `_disposed` flag never tripped. Must come
    // before `_state.dispose()`, so the listeners are gone before the thing
    // they listen to is destroyed.
    _coordinator.dispose();

    // Dispose managers
    _state.dispose();
    _imageManager.dispose();
    _permissionManager.dispose();

    // Dispose error coordinator
    _errorCoordinator.dispose();

    AppLogger.info(
      'RecipeFormViewModel with unified error coordination disposed',
    );
    super.dispose();
  }
}
